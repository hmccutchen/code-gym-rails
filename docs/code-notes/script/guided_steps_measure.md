# `GuidedStepsMeasure`

The measurement slice C of CG-03.3 calls for
(`docs/decisions/system-design-and-debugging.md`, "Guided steps for more
kinds"): before Guided Pattern and Guided Architecture are offered, how
often does the real provider's Guided draft survive the production
boundary and judge? `script/measure_guided_steps.rb` runs it.

## The kinds

`.kinds` reads the registry: every kind that extends
`ExerciseSection::GuidedSteps::Kind` and offers no Guided variant yet.
`.offers_guided?` asks the kind whether it offers Guided where Setup or Add
would show it. For a kind whose support choice sits apart from its variant
slot (`.support_choice_apart?`, Code Review), Setup's support select offers
every mode the kind has, so the answer is whether Guided is one of them;
for every other kind it is whether the Guided support variant is among its
addition or standing variants. So the default list changes on its own when
a kind starts offering Guided. CG-03.3 slice D offered Pattern and
Architecture, and CG-03.4 slice D offered Code Review, so every kind with
Guided steps offers it: the default is empty and `.kinds` refuses it with a
message naming the kinds, where the run would otherwise measure nothing and
report zeros. `--kinds` names kinds from the full Guided
list, offered or not, so `--kinds pattern,architecture` measures them
again and `--kinds system_design` gives a baseline for reading the other
numbers. A kind with no Guided steps is refused.

## `--review-type`

Without it, the forced plan keeps whatever Code Review format today's
plan rolled, multi-file included. CG-03.4 slice C measures each
single-file type on its own, so `--review-type TYPE` pins every section
to one type. `.review_type` accepts a type in
`CodeReview.standing_variants`, and only when Code Review is the one kind
measured, so `bug_hunt` is refused before any call. Since CG-03.4 slice E
that list's types all have Guided steps, `multi_file` and `pr_review`
included, which the paid run E2 measured before E3 offered them; a
junior's `multi_file` plan is one file, as in the product.

The plan comes from the route a learner's Add of that type takes:
`ForcedConceptDrafts.todays_plan` passes `requested_kind` and
`requested_variant` in an inactive schedule context, and
`DailyPlan::CodeReviewFormat` hands the type's `ReviewType#plan_fields`
the production source roll. So a Ruby `application_code` or
`schema_review` section is sometimes grounded in a `RealSource` excerpt,
at production's weight, and `test_file` never is. A grounded section
always gets the same excerpt, the first usable one in the type's
`RealSource` pool: `RealSource.pick` prefers an excerpt the user has never
seen, and the unsaved draft user has seen none, so a run measures one
excerpt, not the pool. The plan is built from `requested_kind` and
`requested_variant` alone; `todays_plan` takes no other schedule key, so a
caller can't make the context active. Each plan is checked
with `CodeReview.guided_format?`, and a format with no steps raises
before the draft. Since E3 that check can't fire for a type `--review-type`
accepts, because every standing type has steps; it stays as a tripwire,
and `guided_spec`'s walk over the standing types holds the same rule. The type is named beside the kind in the plan and
report headers.

Before slice D, dormancy didn't block the run. `CodeReview.guided_format?`
answered no for every format then, but only `DailyPlan#select_delivery_variant` asks it, and
the retry route never calls that: `ExerciseDraft.retry_section` renders
the prompt and ingests from `draft.plan.support_modes`, which the script
sets to Guided. The prompt is the Guided one, ingest stamps
`support_mode: "guided"` and arranges the steps under `answer_key.parts`,
and the judge and its retries read the stamp on the section.

## `--support`

`--support` takes `guided` (the default) or `independent`, from
`SupportModes::MODES` through `.support`, which refuses any other value.
The mode is set in the plan's `support_modes`, so the prompt, ingest's
stamp and the judge follow it, and the plan bound's fake section is
arranged and stamped in it too. An Independent run skips the check that
the pinned format has Guided steps, since it asks for none, and a kept
section with no steps adds nothing to the step counts. The mode is named
in the headers only when it is `independent`, so a Guided report reads as
before. It exists so the paid rerun after the PR Review limits fix
(2026-12-16) can measure about 5 Independent and 5 Guided PR Reviews in
the same run style and compare them.

## `--model`

`--model` drafts and judges on one model in place of each route's own,
keeping each route's effort and reasoning allowance, and picks the provider
and the key to bill: an OpenAI model bills `OPENAI_API_KEY` even with an
Anthropic key set. Without it, the run bills `ANTHROPIC_API_KEY`.
Before the rates print, `check_routes!` refuses any route the run uses
(`PURPOSES`) that the script can't price or the provider can't build, such
as OpenAI's own routes, which have no price here, or `claude-opus-5-5`,
which has no thinking-off setting for the capped judge. So an OpenAI key
needs `--model`, and no paid draft runs ahead of a judge that can't. The
`--out` file is reserved only after that check, so a refused run leaves no
file to block the corrected one. The rates each routed model is priced at print before the
plan or the run. "An OpenAI model" in `docs/code-notes/script/key_sample_drafts.md`
says where those prices come from and how the bound treats an uncapped call.

## The path

Each section is made the way a judged day would make one learner's
section, except where the steps below say otherwise:

1. The draft user is a new, unsaved `User` whose skill level is the
   section's rung, so the prompt and the judge are told the level the
   section is pitched at. The plan is that user's own plan with only the
   measured kind selected and `support_modes` set to the `--support` mode
   for it, so a Guided prompt asks for steps and ingest stamps
   `support_mode: "guided"`.
   The kind is also locked at the rung through
   `ForcedConceptDrafts.rung_draft`, so the rung holds exactly. Rungs go
   in turn through `KeySampleDrafts.rung_for`. Each section's fixed
   concept comes from `KeySampleDrafts.concept_for` over the vocabulary its
   own prompt prints: `ConceptVocabulary.selectable_for_section` with the
   drafted plan's `code_review_mode` and the section's rung, without
   `other`. The plan bound reads its concepts the same way. So a pinned
   `schema_review` run draws only the data-modeling concepts, and the
   other types never draw them; for a kind other than Code Review the mode
   changes nothing. The concept is read from the same draft the section is
   made from, so an unpinned run whose plan rolled a mode gets that mode's
   concepts.
2. The first draft takes `AiService#retry_section` with no cause, the
   route `KeySampleDrafts` uses, so `ProblemSetIngest` and the kind's
   `.reject_unusable!` and `.arrange!` are the production ones. The prompt
   is the retry prompt for one section, not a first draft of a whole day.
3. A first draft the boundary refuses (`UnusableSectionError`) is not what
   production does with a first draft. On a one-section day
   `ProblemSetIngest#reject_unusable_sections!` raises, `AiService` doesn't
   rescue around `ExerciseDraft.call`, and the generation fails with no
   judged retry. The script still hands the refusal to the judged loop as
   the draft's `unusable_sections` entry, so the judged retries run, but
   the section ends as "first draft refused", outside the kept rate, and
   the report says how many of those the retries would have saved. Any
   other failure of the first draft that is the reply's own (unreadable,
   cut off, or declined by the provider) ends the section as "first draft
   failed", counted by its failure code.
4. The draft then goes through `JudgedGeneration` itself, so the judge,
   the number of judged retries (`DailyPlan::Result#judge_retries`), the
   retry's cause line and the drop rule are production's.
   `KeptOnEmpty` differs in one place: a dropped only section is counted
   instead of raising `AllSectionsRejectedError`, which would lose its
   outcome.

## What it counts

`.service` subclasses `KeySampleDrafts.service_class`, so usage stays in
memory (`InMemoryUsage`), no suggested concept is recorded and the spend
cap is the same one. Five hooks write to the current kind's `Tally`:

- `generate_problem_set` counts each draft received and whether its reply
  held `answer_scaffold`. A Guided schema leaves the scaffold out and the
  boundary drops it, and the owner kept the shared prompt line as it is,
  so this count shows whether providers follow the Guided line.
- `retry_section` counts each draft that failed by its code: a kind's
  refusal code, or a failure code such as `invalid_response`, `truncated`
  or `refusal`. A boundary refusal (`UnusableSectionError`) also records
  its message, for the first draft and for each retry alike, through
  `.boundary_message`, which reads the error class and so needs no branch
  per kind. The refusal also records the failed check it names
  (`.failure`, the error's `failure`, such as PR Review's
  `reason_unusable`), or nil for a code with no list of checks. The other
  failures record no message, since a parse error's text can quote the
  reply.
- `judge_section` counts each verdict, its issue types and a rejection's
  principle. It also opens a judge pass for the section it was handed and
  records on it the verdict's status and principle, or, when the judge
  failed, the fallback reason (`AiService.judge_fallback_reason`) and the
  error's message as its detail, such as `invalid PR Review verdict
  fields` or `invalid or ungrounded PR Review assessment
  (evidence_quote_unresolved)`, which names the failed check.
- `parse_json_object` puts each parsed verdict reply (a subject ending in
  ` verdict`) on the open pass, so a reply the verdict check refused is
  still saved.
- `call_and_log` notes when each call starts, and `log_usage` records its
  time by purpose when the call's usage row is written, so a declined,
  cut-off or timed-out reply is timed and each purpose has as many latency
  samples as usage rows. A call stopped before it is sent, by the spend cap
  or a refused credential, writes no row and adds no sample.

Each section ends in exactly one outcome from `OUTCOMES`, named by
`.outcome_name` from the judged loop's outcome and the shipped section:
kept first try, kept after retry (the judge rejected a draft and a retry
was kept), kept unjudged (the judge failed and the kind ships unjudged
sections), dropped, first draft refused, or first draft failed. The tally
counts outcomes per kind and per rung. The kept rate is the kept outcomes
over the sections less those whose first draft was refused. A judge
failure is counted by the `fallback` reason the outcome carries
(`invalid_output`, `truncated`, `refusal` and so on), so every kept
unjudged section has a matching reason. A kept section's steps are read
through `ExerciseSection::GuidedSteps.read` and counted by number, choice
or written, and whether the synthesis is there.

The report reads its lists from their owners: the verdicts from
`JudgeVerdict::STATUSES`, and the boundary refusals from the kind's
`.refusal_codes`, which split the refusal counts from other draft
failures. A list shows only counts above zero, the verdicts and the
outcomes excepted, which always show every entry. Pattern's and
Architecture's `parts_unexpected` can't occur here, since every section is
Guided, so showing every refusal code would print a zero that could never
be anything else.

The terminal prints counts, concept-free, per kind. It never prints a key,
an option or a step's text. It does print each boundary refusal's message
beside its code, with how many times it came: those messages hold only
field names, sizes and counts, such as `reference_design runs 1616
characters, past 1500`, never draft text. `--out` writes every section's
kind, rung, outcome and the boundary refusals it met, in order, empty
when none. Each refusal holds its code, message, failed check and the
refused draft's section as the provider sent it, before ingest re-indented
its code, keys included, which `generate_problem_set` keeps through
`Tally#draft` until the refusal takes it. So a run shows exactly which
check fired on which text. The terminal shows the failed check only as the
name inside the message. The section itself, keys included, is written
only when it was kept, to a new file outside the repository through
`KeySampleDrafts.reserve_out_path!`. The file holds an empty list from the
start of the run and is rewritten after each section, so on every exit it is
valid JSON with every section finished so far. It is deleted after the read
like the key sheet.

Each section's `judge` entry holds the outcome's `principle` and
`fallback` and the judge passes in order, one per judge call, the check
of an edited variant included. The outcome's principle can differ from
every pass's: `JudgedGeneration#admit_variant` turns a PR Review verdict
that disagrees with the key into `underdetermined`. Every pass keeps its
status and principle, or its fallback and detail, and the judge's parsed
reply. For a section that shipped, the reply lets a rerun count the kept
sections whose predicted results differ from the key's, which the
agreement rule no longer compares (owner, 2026-12-16). A pass of a section
that did not ship, whatever its outcome name (a first draft refused and
then dropped included), also keeps the section the judge was handed, so a
rerun shows why a section was lost without changing `JudgedGeneration` or
`PrReview::Judgment`. A shipped section is already in the file, so its
passes leave it out. The same file already holds keys, so these add no new
kind of private text to it.

## Failures and the cap

A failure that is the reply's own is counted against its section where
production counts it, and the run goes on. Which failures those are is
`DesignComparisonReplay::OWN_FAILURES`, read through
`AiService.judge_fallback_reason`: an unreadable reply or verdict, a reply
cut off, and a prompt the provider declined (`RefusalError`), which
production's judged loop also counts against the section. Any other
provider or connection failure (a refused key, a rate limit, a timeout,
the network) raises `Stopped` from the `call_and_log` hook, which
`JudgedGeneration` doesn't rescue, so the run stops at once. Pricing a run
that a refused key or a rate limit has turned into a stream of failures
would measure nothing.

The tallies live on the instance, and `#run` prints the report from
`ensure`, so it prints on every exit: a `Stopped` or spend cap stop with
its message, anything else (Ctrl-C included) with the error's class, which
then goes on. After a stop, the calls of the section in flight are in the
counts, but its outcome is not, and the report says so.

Before each section the cap checks `#section_bound`: the draft and its
judge, once more for each judged retry, at the largest rung's prompt. A
format whose judge checks an edit again adds one more judge call: an
edited PR Review is judged a second time (`JudgedGeneration#admit_variant`),
at most once a run (`#reserve_edit_check`). `#edit_checks` reads that from
the kind (`.ingest_variant?` for the plan's mode), so the script names no
format, and the plan's call count adds the same call. The judge's input is
measured over `FakeService`'s Guided section for the prompt, stamped and
arranged by the kind as ingest would (`.stamp_ingest_variant!`,
`.arrange!`), so a PR Review is bounded by PR Review's own judge request
(`PrReviewPrompt.judge`), which reads the stored steps. Every call is
checked again against its own bound, as in `KeySampleDrafts`.

## Writes

`#call` runs under `ActiveRecord::Base.while_preventing_writes`, which
covers the main thread. `JudgedGeneration` runs the judge and retry
callables on their own threads and connections, so `#read_only_provider`
wraps each one, and the first draft's call, in
`ReviewBaselineExport.read_only`. The draft user is unsaved, and
`KeySampleDrafts.refuse_production!` stops the runner in production.

The measurement covers public judgment and retries only. It skips the CG-06.2
private check so a previously approved sample cannot incur extra paid calls.
