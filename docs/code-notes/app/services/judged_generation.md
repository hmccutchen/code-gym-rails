# app/services/judged_generation.rb

## `.call`

The `finish` callable is called exactly once, as `finish.(set, dropped_concepts:, judge:, unhosted:)`.

## `#call`

`ProblemSetIngest.prune_to_expected_keys` prunes a deep copy. The draft keeps every section's concept, which the finish step's logs and the unhosted-concepts list read.

## `#check_references`

After edits and retries settle, check each remaining eligible reference once. Workers read the final sections. The caller records the closed result and removes failed sections before collecting demand evidence, solving receipts and finding targets. [Decision and call limits](../../../decisions/two-stage-generation.md#private-reference-check-cg-062).

## `#judge_all`

No thread writes to the set. Each thread returns `[key, outcome, section, retry_cause]` from `#judge_outcome`, and `#judge_all` assembles the results after joining them.

## `#resolve_rejections`

Returns one `[key, section_or_nil, outcome]` per rejected key. `#resolve_rejection` returns `[section_or_nil, outcome]`, where nil means a drop. Its `retries` count includes only retries that the judge actually judged, so it matches the length of each retry list and a judge solve's `attempt` never skips a number. `unusable_retries`, present only when one happened, counts the retries ingest refused.

A retry whose section failed its kind's `.reject_unusable!` (`ProviderError::UnusableSectionError`, which `#retry_section` turns into a `RefusedRetry` carrying its refusal code, with the failed check appended when the refusal names one (`#retry_cause`), and logs as `[judge_retry_unusable]`) spends one retry and the loop goes on, since the provider answered and the next try may not repeat the problem (#605). Credential verification errors and definitive model denials abort the run. For explicit routes, rejected credentials, billing failures and unsupported routes also abort. The original error reaches the caller with the provider and purpose that failed. Other failures drop the section at once. That covers a rate limit, a bad key, the deadline and invalid JSON, which would most likely stop a second call too, and also a reply that left the section out or carried another concept, which ingest raises as a plain `InvalidResponseError`. The owner chose to keep those two with the drops.

Each retry is handed a cause (#610): `#draft_cause` gives the first one the draft verdict's `retry_cause`, or the cause of the draft's `Unusable` entry (its code, with its failed check appended when it names one, through `ProviderError::UnusableSectionError.retry_cause`), and the loop then passes the `retry_cause` of a rejected retry or the code of a refused one. A verdict's `retry_cause` is its principle unless the kind's judge names a finer one, as the Debugging judge does with `debugging.<defect>` (CG-01.14). Outcomes, logs and `dropped_sections` keep the principle; `#judge_all` holds each draft's `retry_cause` apart from the outcomes so the logged hash never changes shape. A cause is never the judge's free-text `reason`. `GenerationPrompt::RetryReasons` turns it into the prompt's line, and nil means the prompt gives no reason.

## `#rejudge`

Returns `[section, outcome, settled, retry_cause]`. `settled` is false only when the judge rejected the retry, and only then is `retry_cause` the rejecting verdict's cause for the next retry.

A re-judge fallback keeps the retry, except one with reason `deadline` (`ProviderError::DeadlineError.judge_fallback_reason`), which drops the section through `#unjudged_retry`. The retry replaces a section the judge already rejected, so only a judge that answered may ship it, and a deadline stop leaves no time for another retry. A first-pass judge stopped by the deadline still keeps the draft, since that section was never rejected.

## `#record_attempt`

When the judge could not answer, the method still appends an empty entry to each retry list, so the lists stay aligned with one entry per judged retry.

## `#judge_with_fallback`

Returns `[verdict, ms, identity]`, or `[fallback_reason, ms, identity]` when the judge could not answer, where the fallback's identity also carries `unsolved_detail`.
A failed route check or definitive model denial reaches the caller. An explicit judge that rejects the credential, reports a billing failure or cannot use the selected route also stops generation. Transient failures still use each kind’s existing fallback rules.

With a finding target, `#own_judgment` first runs the kind's own judge when the kind has a `.judge_variant` (Debugging's keep-or-reject judge, which reads the case key), and the finding judge runs only when that judge did not reject (CG-01.14). The finding judge sees only public fields, so for Debugging it cannot see the later stages a broken case gets wrong. A rejection from the kind's judge carries its own `retry_cause`, so the retry names the defect. A kind with no `.judge_variant` makes the one finding call it always made. Both calls share the one start time, so `ms` covers both, and the identity is that of the last call.

## `Provider#judge_identity`

The identity callable reads the provider key and served model from the
worker that ran the judge. Test collaborators can supply a fixed identity.

## `#judge_with_fallback`, the third value

Alongside the verdict or reason it returns the judge's identity from the same `Provider` it called (`judge_identity`, a hash of `judge_provider` and `judge_model`), plus `unsolved_detail` on a fallback. Taking the identity from the provider that judged keeps one factory call per judge call.

The initial draft and each `Retry` carry their own model identity. The
judge attaches that identity to the solve for the attempt it is judging.
An edit check carries the same drafting model and its own judge identity.

## `#fallback_detail`, `#refusal_message` and `#truncation_message`

A `JudgeVerdict::Invalid` message is logged, for every kind, and it is the message a `Solve` keeps as `unsolved_detail`, cut to `REFUSAL_DETAIL_LIMIT` characters in both places, since a message can echo a judge-written value through `inspect`. `JudgeVerdict`'s messages name a missing or unknown value and never quote the submitted `better` (`judge_verdict_spec` words every refusal path with several values of `better` and expects one message). Any other error class keeps its message out of the log, since a provider's error body can echo the section, the key included. A `ProviderError::TruncatedResponseError` message is logged too (`#truncation_message`), and only to the log: it is built by `AiService` from the output-token count alone, never the reply, so the log shows how many tokens the cut-off judge reply used. A solve keeps no detail for it.

## Solves

Each judge pass on a kind with `judge_solve_options` becomes a `JudgedGeneration::Solve`, kept on that kind's `SolveChain` and handed back on `AiService::JudgedSet#solves`. They never enter `outcomes` or the `finish` call, because `outcomes` is the `[difficulty_diagnostics]` payload and a solve carries the answer key.

`shipped` and `never_shown_reason` are decided from the control flow, never by comparing sections afterwards:

- `#judge_outcome` settles the chain at attempt 0 when the draft is kept, edited or unjudged.
- `#rejudge` settles it at the retry's number when the retry is kept or edited, and `#unjudged_retry` does when a re-judge fallback keeps the retry. A deadline stop settles nothing.
- `#confirmed_edit` tells the chain which version of the attempt is its candidate: the edit check when the edit was kept, the pre-edit draft when it was reverted (with `#revert_reason`, the same three tests that decide the revert).

`#call` tells each chain whether its kind is in `dropped`, the list that becomes `dropped_sections`, and `SolveChain#solves` turns the settled attempt and that fact into the two columns: see its own note.

The chains are built per planned kind in `#initialize`, before any thread starts, so each thread only touches its own kind's chain and the hash is never written concurrently.

## `#record_pass` and demand capture

The original or retry pass captures optional demand evidence only for a keep.
`DemandJudgment.from_pass` owns the kept-pass evidence policy. Kinds with a blind
solve also require the existing matched result to be true.
Every pass clears the earlier capture before this check. Edit checks record
solves through their separate path and never populate demand evidence, so an
accepted edit or a restored original has no observation. Ordinary acceptance,
solve recording, retries and call budgets retain their existing behavior.

## Reminders a section used

`ReminderClaims` takes `reminders_used` off a section as soon as the draft or
a retry arrives, so no judge prompt, log line, solve record or stored set
carries it. The claim is kept by section key, and a retry replaces it, because
a retried draft is never delivered. The last claim is checked once more
against the final section, since a judge's edit can remove a term. A dropped
section used nothing. The result travels on `AiService::JudgedSet#reminders`
as a count and ids, or nil when nothing was offered.
