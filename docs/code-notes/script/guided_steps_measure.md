# `GuidedStepsMeasure`

The measurement slice C of CG-03.3 calls for
(`docs/decisions/system-design-and-debugging.md`, "Guided steps for more
kinds"): before Guided Pattern and Guided Architecture are offered, how
often does the real provider's Guided draft survive the production
boundary and judge? `script/measure_guided_steps.rb` runs it.

## The kinds

`.kinds` reads the registry: every kind that extends
`ExerciseSection::GuidedSteps::Kind`, less System Design, which has been
offered since CG-01.12. `--kinds` narrows the list and refuses a kind
outside it.

## The path

Each section is one learner's section as a judged day would make it:

1. The plan is the draft user's own plan with only the measured kind
   selected and `support_modes` set to Guided for it, so the prompt asks
   for steps and ingest stamps `support_mode: "guided"`. The kind is
   locked at one rung through `ForcedConceptDrafts.rung_draft`. Rungs go
   in turn and concepts cycle through the kind's selectable vocabulary,
   without `other`, shifted once per pass through the rungs, through
   `KeySampleDrafts.rung_for` and `.concept_for`.
2. The first draft takes `AiService#retry_section` with no cause, the
   route `KeySampleDrafts` uses, so `ProblemSetIngest` and the kind's
   `.reject_unusable!` and `.arrange!` are the production ones. The prompt
   is the retry prompt for one section, not a first draft of a whole day.
3. A draft the boundary refuses (`UnusableSectionError`) becomes the
   draft's `unusable_sections` entry, the way `ExerciseDraft.call` hands
   one in, and any other reply failure drops the section.
4. The draft then goes through `JudgedGeneration` itself, so the judge,
   the number of judged retries (`DailyPlan::Result#judge_retries`), the
   retry's cause line and the drop rule are production's.
   `KeptOnEmpty` differs in one place: a dropped only section is counted
   instead of raising `AllSectionsRejectedError`, which would lose its
   outcome.

## What it counts

`.service` subclasses `KeySampleDrafts.service_class`, so usage stays in
memory (`InMemoryUsage`), no suggested concept is recorded and the spend
cap is the same one. Four hooks write to the current kind's `Tally`:

- `generate_problem_set` counts each draft received and whether its reply
  held `answer_scaffold`. A Guided schema leaves the scaffold out and the
  boundary drops it, and the owner kept the shared prompt line as it is,
  so this count shows whether providers follow the Guided line.
- `retry_section` counts each refusal by its code (`parts_unusable`,
  `parts_unexpected`, another kind code, or a failure code such as
  `invalid_response`).
- `judge_section` counts each verdict, its issue types and a rejection's
  principle, and an unreadable verdict.
- `call_and_log` times each call by purpose.

A section is then counted as kept first try, kept after a retry (a judge
rejection or a refused draft), kept unjudged (the judge failed and the kind
ships unjudged sections) or dropped. A kept section's steps are counted by
number, choice or written, and whether the synthesis is there.

The terminal prints counts, concept-free, per kind. It never prints a key,
an option, a step's text or a reason. `--out` writes the kept sections,
with their keys, to a new file outside the repository through
`KeySampleDrafts.reserve_out_path!`, rewritten after each section, so it is
deleted after the read like the key sheet.

## Failures and the cap

A failure that is the reply's own (`InvalidResponseError` and its
subclasses, an unreadable verdict) is counted where production counts it.
Any other provider or connection failure raises `Stopped` from the
`call_and_log` hook, which `JudgedGeneration` doesn't rescue, so the run
stops at once and the section in flight isn't counted. Pricing a run that a
refused key or a rate limit has turned into a stream of failures would
measure nothing.

Before each section the cap checks `#section_bound`: the draft and its
judge, once more for each judged retry, at the largest rung's prompt. The
judge's input is measured over `FakeService`'s Guided section for the
prompt. Every call is checked again against its own bound, as in
`KeySampleDrafts`.

## Writes

The run is wrapped in `ReviewBaselineExport.read_only`, and each judge and
retry callable is wrapped again, since `JudgedGeneration` runs them on
their own threads and connections. The draft user is unsaved, and
`KeySampleDrafts.refuse_production!` stops the runner in production.
