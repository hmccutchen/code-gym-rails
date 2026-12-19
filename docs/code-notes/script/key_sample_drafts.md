# `KeySampleDrafts`

Drafts sections for the sampled key read between the two stored-keys PRs, run
as `script/draft_key_samples.rb KIND OUT_PATH`. The owner is the app's only
user and their days rarely hold `security_review`, `plan_review` or
`pseudocode_to_code`, so those three kinds are read from drafts
(`docs/decisions/stored-answer-keys.md`, "The rarer kinds are read from
drafts"). `KINDS` lists them. `code_review` (`TRIAGE_KIND`) is drafted too,
with or without `--triage`, which adds only the blind solve
(`docs/code-notes/script/key_triage.md`). A `code_review` drafted like the
other kinds wouldn't match a real one: its fixed concept could contradict
the plan's rolled content mode, and its judge edit would skip the scenario
restore `JudgedGeneration` does for a `RealSource` section. So each kept
`code_review` takes the next mode in `KeyTriage::MODES`, its concept comes
from that mode's vocabulary, and `.plan_for` gives the draft a plan with
that mode, no `RealSource` and one file, since multi-file waits for launch
B. The owner asked on 2026-10-30 for a smaller `code_review` set without
the solve, which is why drafting and solving are separate.

## The path

Each draft calls `AiService#retry_section`, the route a judge rejection takes
on a real day, with one concept and one rung fixed and the kind locked at
that rung through `ForcedConceptDrafts.rung_draft`. So `ProblemSetIngest`,
`PlantedKey` cleaning and the `[planted_key]` line (logged `attempt=retry`,
outside the stop rule's count) are the production ones. The prompt is the
retry prompt, not the first-draft one a day mostly ships: it asks for one
section, with the line saying the concept is fixed because a section was
rejected, and none of the lines comparing with other sections. Drafts show
whether the generator plants a correct key for the kind; they don't
reproduce a first draft. The draft is then judged by `#judge_section` on its
own route, and a prose edit is applied with `JudgeVerdict#apply`.

Rungs follow the kept sections, so a rejection doesn't skip one: the first
four kept sections cover every rung. Concepts cycle through the kind's
selectable vocabulary at the section's rung, without `other`. Index `i`
draws position `(i + i / lcm(n, r)) % n`, where `n` is the vocabulary's
size and `r` the number of rungs. Within each stretch of `lcm(n, r)`
indexes the concepts run in order, so the first `n` indexes draw every
concept once. At the end of each stretch the concepts and rungs would line
up the same way again, so the position shifts by one; after `n x r`
indexes every concept has met every rung. The rotation once shifted once
per pass through the rungs instead, and when the size was a multiple of
five it never reached every fifth concept: a `schema_review` run never
drew `unsafe_migration`. `key_sample_drafts_spec` checks the coverage over
every real vocabulary. The rotation is the class methods `.rung_for` and
`.concept_for`, which `GuidedStepsMeasure` calls too.

A rejected draft, a draft whose key ingest dropped (never sent, unusable or
too long; the `[planted_key] attempt=retry` log line says which), and a provider, verdict
or connection failure are counted, not kept, and another draft is made, up to
`ATTEMPTS_PER_SECTION` drafts for each section asked for. A section ingest
refuses raises `ProviderError::InvalidResponseError` and counts as a failure.

## The triage solve

With `--triage`, each kept section gets one more call after its judge,
`solve_section`, which `.service` adds beside the drafting routes. A solve
that fails counts as a failure, and its section is left out like a rejected
draft. The entry gains the mode, the outcome and the solver's reply, and the
file holds only `KeyTriage.sheet_sections`, every disagreement and unlocated
section and one agreement per mode, plus the summary.

## What it writes

The draft user is an unsaved `User`, so `DailyPlan` and `recent_performance`
read no history, it has no featured concept, and the draft lands in no day. `.service` builds on
`InMemoryUsage.provider` (`script/in_memory_usage.rb`) to keep usage in
memory for the cost line instead of writing `ApiUsage` rows, and records no
suggested concept. The run is wrapped in `ReviewBaselineExport.read_only`, so a
write the override misses fails loudly instead of landing, and
`.refuse_production!` stops the runner in production.

`.reserve_out_path!` creates the output file before any billed call. It
refuses a missing directory, an existing file, and a path inside the
repository, resolving symlinks in the directory. The file is rewritten after
each kept section and once more when the run ends, even on Ctrl-C, so an
interrupted run keeps what it paid for. It holds answer keys, so it is
deleted after the read, like the key sheet.

`.service_class` returns the class `.service` instantiates, so
`script/guided_steps_measure.rb` can add its counting hooks on top of the
same billed, capped routes, and `.cost_line` is a class method for the same
reason.

## The spend cap

`--max-cost DOLLARS` is required with `--run`, and builds a `SpendCap`
(`docs/code-notes/script/spend_cap.md`) that `.service` hands to its
overrides. Every bound comes from one formula, `.bound`: the input at three
characters a token, which errs high for code, plus the call's full output
cap, at its route's price. The plan's total uses it too, so the plan and the
cap can't disagree. A model with no price raises instead of counting as
free.

- **Before each section,** `draft_one` checks `#section_bound`: the draft,
  the judge and, with `--triage`, the solve together. So a stop falls
  between sections, and no paid draft is thrown away for want of its judge
  or solve. That needs about $0.36 of headroom for a `code_review` section,
  so a run can stop up to that much short of the cap.
- **Before each call,** `call_and_log` checks that call's own
  `.request_bound`, as a backstop for a prompt longer than the plan
  measured.
- **After each call,** `log_usage` adds the reported usage's cost and prints
  the running total. A timed-out call reports no tokens though the provider
  may have billed it, so it is counted at its bound and the line says so.

When a check fails, `SpendCap::Reached` ends the run before anything is
sent: the sections already kept stay in the file, and the tally's `stopped`
line, printed and written, says what it stopped on. A retry the client makes
on a 429, a 5xx or, for a call that isn't long-running, a timeout goes
through no override, so it isn't checked again. A failed request is rarely
billed.

## An OpenAI model

`.service`, which `draft_key_samples.rb` uses, stays on Claude: its triage
solver routes only Claude models. `GuidedStepsMeasure.service` builds through
`.service_class(provider:, model:)` on the provider `.provider_for` returns,
which the owner decided on 2026-12-19 (PR #1022): `--model` picks the
provider, and the key must belong to it. With no `--model` the key picks, as
`AiProvider.detect` says, and Claude when there is no key, as for a plan
(`PLAN_ONLY_KEY`). Any other key `AiProvider.detect` doesn't recognize, such
as one with a stray space, is refused, naming its variable and never the
key, so it can't reach another provider's authorization header. A
key of the other provider, a model neither table prices and a provider with no
table (Gemini) are refused before any call. `.key_from` reads the key
variable of the provider `--model` names, so with both keys set an OpenAI
model bills the OpenAI key; without `--model` the Anthropic key wins. With
`model:`, every route but the triage solver's sends that model and keeps
its own effort and reasoning allowance. `#check_routes!(purposes)` is the
preflight: for each purpose it refuses a routed model the provider's table
doesn't price, then builds the request through the provider's own
`request_body` with the purpose's call profile, so a route the provider
would refuse (`UnsupportedRouteError`, such as a capped call on a model
with no thinking-off setting) is refused before any call. It copies no
provider's list of supported models.

Prices and output limits are looked up in one table per provider
(`MODELS`), never by guessing the provider from a model name. Claude's is
built from `ClaudeService::PRICE_PER_MILLION` and `MAX_TOKENS`, so the
script and the app share those rates. The app prices only Anthropic rows
(`AiService.prices_usage?`), so OpenAI's live here in `OPENAI_MODELS`, for
the cap and the report alone. They are list prices from third-party
trackers, read on 2026-12-19 and not confirmed on OpenAI's own pricing
page, which is why they stay out of the app: the Account page would show
them as fact. `#rates_lines` prints the rates, output limit and source of
each model a run routes, before the plan or the run, so a wrong price is
visible before money is spent.

`.output_ceiling` gives the output a bound assumes. A capped call writes its
cap plus its route's reasoning allowance, since `OpenaiService` adds the
allowance to `max_output_tokens`. An uncapped call is capped by nothing on
OpenAI, so its bound is the model's own output limit (128,000 tokens for
`gpt-6.2-sol`). Claude always sends `ClaudeService::MAX_TOKENS`, so an
uncapped Claude call keeps that bound. One PR Review section's worst case on
`gpt-6.2-sol` is then about $5, so a run with a small cap stops between
sections early; the real cost of a section is far lower ($0.07 on average in
the 2026-12-19 run). `#spend_bound` gives the plan and the section check the
same bound the per-call check uses.

## The plan

Without `--run` it prints the most calls it can make, before
`ClaudeService`'s own retries on a connection error, 429 or 5xx, and a bound
with every call at its output cap (`ClaudeService::MAX_TOKENS` for the retry,
`CallProfiles::JUDGE_MAX_TOKENS` for the judge, the same `MAX_TOKENS` for
a solve, which sets no cap of its own) and no caching, from `.bound`. With `--triage` the
plan adds one solve per draft, since a failed solve discards its section
and another draft follows. The retry's
input is measured from the prompt a real retry sends, ladders included, by a
service that stops at the provider call. The judge's input is measured over
`FakeService`'s canned section. Both are counted at three characters a
token. Real drafts write
far less than the cap, so the run's own cost line, from the reported usage,
is the number to record.

## `--mode bug_hunt`

`--mode bug_hunt` drafts `code_review` on the `bug_hunt` mode for the
measurement in `docs/code-notes/script/bug_hunt_measure.md`. Each draft's
plan is the day's plan with the mode, the entry's `code_review_gotcha`, no
`RealSource` excerpt and a single file, and `ForcedConceptDrafts.todays_plan`
builds it in the user's zone (#704). The script walks the
language's `BugHuntGotchas` registry in list order, one kept section per
entry, with the entry's concept fixed. A rejected or failed draft tries
the same entry again, within the usual two attempts a section, so the
kept sections line up with the entries. `--count` defaults to the number
of entries and can't exceed it. `--entries ID,ID` drafts only the named
entries, in the order given, for a partial re-measure. Each kept entry
adds `registry_id` and `purpose` beside the key-sheet fields, which
`bug_hunt_measure.rb build` reads. `--mode` refuses `--triage` and any kind
but `code_review`, and everything else about the run (the read-only
transaction, the output path outside the repository, `--max-cost` and the
plan-only mode) is unchanged.

## `.worst_case_label`

A call whose token counts are unknown is charged to the spend cap at its
worst case, since the provider may have billed it. Two things mark counts
unknown: a timeout, and a reply whose usage block `UsageCounts` could not
read (#770). The cap's line names which one it was, so an unreadable reply
is never reported as a timeout (#773).
