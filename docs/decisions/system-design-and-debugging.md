# System Design and Debugging

CG-01 adds two assessed kinds: System Design ("Design from requirements"),
where the learner designs a small system from stated requirements, and
Debugging ("Symptom-first debugging"), where the learner works from a symptom
to its cause through two or three stages of evidence. Each comes in a Guided
and an Independent support mode. The product decisions are the owner's, from
the CG-01 roadmap and the implementation specification of 2026-12-10. This
doc records how the code carries them, one slice at a time.

## System Design (CG-01.12)

CG-01.12 offers System Design. Debugging stays dormant.

### Which mode a section gets

One authority decides whether a section is Guided or Independent:
`DailyPlan::SupportMode`, applied by `DailyPlan::Result#select_delivery_variant`
once the plan's kinds, assignments and tracks are known. It takes, in order:

1. **An Add request.** The learner chose Guided or Independent for this one
   exercise. A deliberate choice wins, as it does for the Code Review type.
2. **A target on the section.** If the plan put a retention check, a
   reinforcement entry, a drill or a finding on the section, it is
   Independent. Guided work cannot move mastery or resolve a finding, so a
   target on a guided section would be spent on work that cannot count.
   `Result#targets?(kind)` is the one list of targets, which
   `Result#assigned_objective?` reads too.
3. **The standing choice** saved in Setup (`users.section_kind_variants`),
   read from the captured settings as the Code Review standing type is.
4. **The rung's default:** Guided at junior, Independent at every other
   level, read from the captured `kind_rungs`. A junior moves to
   Independent once their last three reviewed Guided sections of the kind
   (`GUIDED_PASSES_TO_INDEPENDENT`) each got a passing AI rating
   (`DailyResponse::AI_RATING_FAVORABLE`). The owner chose this on
   2026-12-11 over keeping juniors Guided for good, because Guided work is
   never level evidence: a junior on Automatic would otherwise never earn a
   level suggestion for the kind. `PracticeGeneration.capture` counts the
   run (`GuidedPasses`) under the user lock, as it captures `kind_rungs`,
   so `DailyPlan::SupportMode` stays pure. A failed Guided section, from a
   Guided Add for example, puts the default back to Guided until a new run
   of passes. Setup's note says this.

Before this release a mode could arrive only through
`DailyPlan::CodeReviewFormat`, which runs before selection and so cannot
see the section's targets, and `#select_delivery_variant` returned early
on a resolved Code Review type. The decision now runs first in
`#select_delivery_variant`, before that early return, so a Code Review type
chosen on the same plan never skips it. `CodeReviewFormat` only carries
the Add request through (`requested_support_modes`); it decides nothing
about support. `DailyPlan` still reads no `KindDifficulty`: the rung comes
from the `kind_rungs` that `ExerciseDraft` captured. The choice never
changes the difficulty: a Guided section is pitched at the same rung.

### Generation and the boundary

The planned mode reaches generation as `support_mode:` and ingest as the
boundary check's `support_mode:`, and ingest stamps it on the section.

- Both modes get a short scenario, 2-5 functional requirements, 2-3
  constraints and one open design objective. The hidden `answer_key` holds
  one viable reference design and the decisions it turns on.
- An Independent section gives no breakdown, and ingest refuses one that
  arrives with steps.
- A Guided section adds 3 to 5 steps chosen for the exercise and a closing
  synthesis. A step is a choice (a best option and one or two plausible
  weaker ones) or a short written answer. Ingest refuses unusable steps,
  then rolls each choice's option order and moves the best option into
  `answer_key`, as Design Comparison does with its pieces.
- The section judge is the ordinary one, with a task and guidance per mode.
  It rejects underdetermined requirements, a demand that does not fit the
  level (a junior task about scale), an implausible option, steps that give
  the whole design away, and an Independent section that names the design.
  It never sees the answer key, so it cannot check the reference design or
  a choice step's keyed option.
- Nothing checks the reference design or the keyed options before
  delivery. Plan §4 gave the judge that check; this is a departure from
  it, decided by the owner on 2026-12-11. Grading is written so a wrong key
  cannot cost a grade by itself: the reference is one viable design, each
  keyed option is the sample design's choice, and a different choice is a
  miss only when the chosen option fails a stated requirement or
  constraint.

The concept a junior section may be offered leaves out the three
scale-heavy concepts (`SystemDesign::JUNIOR_EXCLUDED_CONCEPTS`:
`load_growth`, `migration_path`, `consistency_requirements`), through the
kind's `.narrow_vocabulary`, as the owner chose on 2026-12-11. A plan
reads the strictest list, as it does for every kind, so it never targets
those three on a System Design section. The vocabulary itself is
unchanged.

### Grading and the page

One grade per section, no new review field, `RUBRIC_VERSION` unchanged. The
grader judges against the stated requirements and the rung, accepts any
defensible design, and never marks down what the task did not ask for. The
reference design and the keyed options appear only after the section is
reviewed, each keyed option labelled as the sample design's choice.
`SystemDesign::Parts.read` is the one reader of a stored Guided section,
using `StructuredAnswer`'s shape check: the steps, the learner's answer to
each, and the key. The page and grading read it, and the explanation,
follow-up and learner item prompts get the answer in words through the
kind's `.answer_in_words`, not the raw `parts:` string. A step
has no reason field of its own: the grader reads the learner's choice
against the stated requirements and constraints. `SectionContext` gives the duck and the other pre-submission
contexts the requirements, constraints and steps, never the answer key or
the `support_mode` stamp.

The section shows its concept and glossary before submission, as Design
Comparison does, but its concept reference starts closed
(`.reference_opens_before_answer?` is false), since a reference on
`failure_recovery` or `state_ownership` would describe part of the design.
Now that the kind is offered, `ConceptBucket` lets its bucket reach Learn,
Progress, guides and drills, as the foundation section planned.

### Findings

An Independent System Design section can start a CG-02 finding, host
scheduled finding practice and resolve a finding. A Guided section can do
none of these, as plan §6 states.

- **Criteria.** `FindingCriterion::ALL` has one draft criterion for each
  concept the plan can target on the kind, seven in all. The owner reviews
  them before merge. `load_growth`, `migration_path` and
  `consistency_requirements` have none: the plan reads the junior
  vocabulary at every level, so it never puts them on a System Design
  section, and a learner could accept practice on one that never arrives.
  `finding_criterion_spec` pins this, so a criterion for one of them waits
  for the plan to read the rung.
- **The anchor.** Each criterion quotes the stated requirement or
  constraint the design missed: `functional_requirements` for
  responsibilities, interactions, interfaces and state ownership, and
  `constraints` for persistence, failure recovery and operating limits.
  Both are learner-visible lists. `FindingCriterion.anchored?` accepts a
  list artifact when the quote sits inside exactly one item, once, and
  `.artifact_text` joins the items one per line for the freshness check
  and the judge's prior artifact. The scenario and question do not hold
  the facts a design is graded on, and the reference design is answer-key
  data that must not reach the judge or the page before review.
- **Guided work.** A Guided section is not mastery evidence
  (`SupportModes#mastery_evidence?`). `FindingSource.eligible_section?` now
  asks that hook, so Guided work starts no finding, and `mastery_tag` is
  nil for it, so `FindingTargetGrade` binds nothing and no finding effect is
  recorded. The finding stays scheduled and comes back on an Independent
  section. `.finding_artifact?` checks only the two lists, in either mode.
- **Hosting.** `.finding_host?` is true and reads no support mode.
  `DailyPlan::FindingOpportunity#eligible?` resolves the variant before the
  plan carries a `finding_source`, so a junior's section still looks Guided
  there. Once the finding is on the plan, `Result#targets?` makes
  `DailyPlan::SupportMode` choose Independent.
- **Short tasks.** The kind's `.finding_shape` asks a scheduled judge and an
  immediate task for both lists (`.finding_fields`), and an immediate task
  also for a reference design, which System Design's boundary requires.
  `ImmediateFindingPlan#section_for` keeps only the public fields, so the
  reference design is never stored on the attempt or shown. It checks each
  field against the type `#shape` declares: a list of strings for the two
  lists, a string for every other field.

System Design is still not a recall context. That waits until a person
has read real sections.

### Deployment (CG-01.12)

CG-01.12 adds no migration, but it is the first release that writes System
Design rows: a `support_mode` stamp, a Guided section's steps, and a
`parts:` answer.

- **When to deploy.** Deploy while no set is open, and let both services,
  web and worker, finish deploying before anything generates. A worker still
  on CG-01.11 cannot plan a System Design section, and a web service still
  on CG-01.11 cannot show a Guided section's steps or read its `parts:`
  answer.
- **Rollback floor.** Once a Guided section exists, CG-01.12 is the rollback
  floor: CG-01.11 renders a stored System Design section but has no form for
  its steps, so an open Guided set could not be answered. Before rolling
  back to CG-01.11 at all, run its read-only queries under
  [Deployment](#deployment) in the foundation section below.
- **Checking for open Guided sets.** This read-only query counts Guided
  sets not yet submitted. Any count above zero means a rollback below
  CG-01.12 would strand them:

```sql
SELECT count(*) FROM daily_exercises e LEFT JOIN daily_responses r ON r.daily_exercise_id = e.id WHERE e.problem_set -> 'system_design' ->> 'support_mode' = 'guided' AND r.submitted_at IS NULL;
```

## Debugging (CG-01.13)

CG-01.13 builds the Debugging artifact, its judge, the stage lifecycle and
grading, and a minimal Today view. The kind stays unoffered: `offered?` is
false, so it reaches no Add, Setup, planning, scheduling or Learn surface,
and `GuidedPasses` and the dormancy specs are unchanged. Guided format,
the Learn guide, finding criteria, scheduling and progression are CG-01.14.

### How a section exists without being offered

Nothing plans a Debugging section, so no learner meets one. A section
exists only where a caller names the kind:

- `GenerationPrompt` given a `kind_rungs` entry for `debugging`, and
  `ProblemSetIngest` given `daily: [ExerciseSection::Debugging]`, so its
  layout resolves the key. `JudgedGeneration` runs the Debugging judge on
  it like any other kind.
- `FakeService` adds a Debugging case to a draft only when the prompt's
  schema asks for one, so every existing fake set is unchanged.
- A stored set whose `section_order` manifest lists `debugging`. The page,
  the stage endpoint, the duck and review read it through the active
  section keys like any other kind. Specs build such sets directly.

`ExerciseSection::DormantKindError` is removed with the hooks it guarded.

### The case and the boundary

One generation call writes the whole case, so the evidence of every stage
is fixed before the engineer answers anything. The engineer sees the title,
scenario, symptom and the stage 1 question; one or two later stages and the
private key (causes, causal chain, alternatives, discriminating
observations) sit under `answer_key`. Stripping `answer_key` therefore
removes everything hidden, and `ExerciseSection.all_answer_key_fields`
stays at two entries. `.reject_unusable!` bounds every field at the
boundary. The stage 1 question decides how many stages a case has, so a
case without a usable one is refused as `stages_unusable`, the same code as
unusable later stages, and its retry line names both. `.arrange!` deletes
any `frozen_stages` or `revealed_stages` a provider wrote, since the server
alone writes those.

### The judge

The Debugging judge (`Debugging::Judgment`, text in `DebuggingPrompt`) sees
the key and keeps or rejects the case. It rejects an incoherent causal
chain, a case with no plausible alternative, an unsolvable case, evidence
out of order, a stage 1 that leaks the cause, and an underdetermined case.
It never edits, since rewriting one stage could break the order of the
evidence. A judge failure drops the section; there is no fallback to the
ordinary judge. Each defect maps to an existing `JudgeVerdict` principle,
which outcomes and logs record, and a retry names the defect's own fixed
`RetryReasons` line (`debugging.<defect>`, CG-01.14), since three defects
share `reasoning_failure`, whose line is written for a leak.

The key reaches only this judge and grading.

### Stages

There is no provider call between stages.

- The open stage's draft is the section's answer, `answers["debugging"]`.
- `POST /responses/debugging_stage` freezes the posted answer into
  `debugging_stages` under `DailyExercise#with_response_locked`, clears the
  draft and returns the stage it froze, with the answer as stored, and the
  next stage, both rendered by the server from `Debugging.visible` with the
  partials the page uses. It refuses a stage number that is not the open
  one, a blank answer and the last stage, and answers a repeat of the stage
  just frozen with the same reveal. A repeat shows the stored answer, so a
  second tab or a retried post shows what was locked in rather than what it
  posted. Both replies carry the open stage's draft as stored, which the
  page puts in the answer field, so a second tab keeps the next-stage draft
  the first tab saved instead of emptying it.
- The freeze returns one outcome value built under the lock: the status, the
  frozen stage as stored, the open stage and the stage count. The reply is
  built from that value alone, so a freeze another tab commits after the
  lock is released never changes it.
- It freezes the text the page posted, not the saved draft, so typing that
  autosave has not sent yet is kept. The post sends it under `answers`, so
  the log filter covers it.
- An autosave names the stage its page shows. A tab still showing an
  earlier stage gets autosave's 409, and `DailyResponse#draft_token`
  covers the frozen counts, so an offline copy from before a freeze is not
  restored over it. The draft scope is unchanged, since a new scope would
  empty the duck threads.
- Submitting freezes the last open stage, so the frozen stages are every
  stage reached.
- Start over is refused once any stage is frozen: the engineer has seen
  evidence that a fresh start would hide again. Regenerate is still allowed,
  since it replaces the case.

### What each stage may show

`Debugging.visible(section, through:)` is the one projection for the page,
the duck and the duck's explanation request: the section without its key,
plus the stages up to the open one. `DailyExercise#visible_section` reads
the open stage from the response. The concept, glossary and reference stay
hidden until submission, since the concept names the cause.

### Grading

One grade per section. The grader gets the key and, for each stage, the
evidence visible when it was answered and the frozen answer, and judges each
stage only on that evidence. It credits discriminating observations and
qualified diagnoses and never rewards a guessed cause. A stage never reached
is marked ungraded.

### Deployment (CG-01.13)

CG-01.13 adds no migration. It is the first release that writes
`debugging_stages`, but only for a Debugging section, which nothing plans,
so production gains no such rows from this release alone.

- **Rollback floor.** Once a Debugging set exists, with or without a frozen
  stage, CG-01.13 is the rollback floor: CG-01.12 cannot grade a Debugging
  section, and it would show a frozen stage's draft as empty.
- **Checking before a rollback.** This read-only query counts responses
  holding a frozen stage and sets holding a Debugging section. A rollback
  below CG-01.13 is safe only when both counts are zero:

```sql
SELECT (SELECT count(*) FROM daily_responses WHERE debugging_stages <> '{}'::jsonb) AS frozen, (SELECT count(*) FROM daily_exercises WHERE problem_set ? 'debugging') AS debugging_sets;
```

## Foundation (CG-01.11)

The foundation ships before anything writes a System Design or Debugging
section. Before it, the code failed on an unknown kind: the page could not
render one, `ConceptBucket` had no vocabulary for its bucket, and mastery
reconciliation refused its section key. Registering both kinds while they
are still dormant removes that risk, and it sets the rollback floor: once a
later release writes rows, rolling back below this release breaks reading
those sets.

### Two dormant kinds

`ExerciseSection::SystemDesign` and `ExerciseSection::Debugging` are appended
to `ExerciseSection.all`, never inserted, so every stored layout and every
reader that sorts by registry order keeps its order. Each extends
`ExerciseSection::Dormant`:

- **Not offered.** `.offered?` is false. Every place that lets the learner or
  the planner choose a kind reads `ExerciseSection.offered`, so neither kind
  can be planned, added, chosen in Setup, swapped into the regular pair,
  scheduled for a finding or used as a recall context. Neither is in any
  layout slot. `.recall_context?`, `.finding_host?` and `.finding_artifact?`
  keep their false defaults.
- **Fails loudly when reached.** The hooks that plan, draft, judge or grade
  the kind raised `ExerciseSection::DormantKindError` until CG-01.13
  defined them (see [How a section exists without being offered](#how-a-section-exists-without-being-offered)).
- **Readers tolerate it.** The page renders the section with the shared
  scenario and question and a textarea answer, History and the review
  render it, and mastery, the rung ledger and account deletion read it like
  any other kind. `SectionKindGuide` and the locale have copy for both.

A kind stops being dormant when its class drops the `extend`. System Design
did so in CG-01.12. Debugging's hooks become defined in CG-01.13, while its
`.offered?` stays false through that slice; Debugging becomes offered in
CG-01.14.

### Own buckets

Each kind records under its own language-independent bucket (`system_design`,
`debugging`) with its own vocabulary in `ConceptVocabulary`, shared with no
other list. Bug Hunt keeps its own identity under Code Review; the two
Debugging formats never pool evidence. `ConceptBucket.valid_identity?`
accepts both buckets, so stored mastery rows validate. While the kinds are
dormant, their buckets stay out of `ConceptBucket::LANGUAGE_INDEPENDENT`,
which is derived from the offered kinds, so Learn, Progress, recognition
guides, drills and recall list nothing from them.

The concept lists are a first draft taken from the grading criteria in the
specification (responsibilities, interfaces, state, failure handling,
consistency, growth and migration for System Design; common causes such as a
timing boundary, a duplicated side effect, a cache stampede and lock
contention for Debugging). Nothing reads them while the kinds are dormant,
so they can be revised before CG-01.12 and CG-01.13.

### Support modes

`ExerciseSection::SupportModes` gives each kind a Guided and an Independent
variant (`system_design_guided`, `system_design_independent`,
`debugging_guided`, `debugging_independent`). Keys are unique across every
kind. `addition_variants` and `standing_variants` stay empty for both kinds
until CG-01.12 and CG-01.14 offer them.

A plan names a mode through `support_modes: { kind_key => mode }`.
`ProblemSetIngest` stamps `support_mode` on that kind's section and strips a
provider-written one, since it is one of `SERVER_STAMPS`; the judge strips
it with the other stamps. No plan names a mode yet, so nothing is stamped.
The stamp is named `support_mode` because `practice_adjustment` already has a
`"support"` mode that means something else.

### Normal demand

The specification's evidence table says guided work counts toward exposure,
completion and workload, but not toward `ConceptMastery`, `RungLedger`,
`LevelSuggestion` or finding resolution, and cannot host finding practice.
`SectionDemand` is the one rule: `.reduced?` (eased or guided) and `.normal?`
(a known rung and not reduced). Every reader that tested `eased` now reads it.
Readers that never required a rung stamp read `.reduced?`, so their answer
for older sections without `pitched_at` does not change. A guided section is
also not mastery evidence for either kind (`SupportModes#mastery_evidence?`),
and a guided section that addresses a finding records the adjustment
`guided` with the effect `normal_retry`. No System Design section reaches
that path, since a Guided one carries no mastery tag to bind a target to
(see [Findings](#findings)).

### Answers and stages

A Guided answer is canonical JSON behind a `parts:` prefix in the existing
one-string-per-section answer, checked against the section's part and option
ids (`StructuredAnswer`). An all-blank encoding counts as unanswered, through
the existing `DailyResponse.answered?` authority. Only the two new kinds read
the prefix.

`daily_responses.debugging_stages` (jsonb, non-null, `{}`) will hold the
Debugging stage answers frozen before later evidence is shown. This release
ships only the reader (`DebuggingStages`); CG-01.13 adds the writer. Account deletion already removes
the whole response row, so the deletion map needs no new entry.

### Shared-code fixes

`DailyPlan::CodeReviewFormat` used to treat any requested variant as a Code
Review format: it asked the variant for `code_review_mode` and replaced the
planned Code Review fields with the variant's. A variant of another kind now
keeps the planned Code Review format (automatic or standing) and merges its
own fields into it, and only a Code Review variant counts as a requested Code
Review type. Every answer carries `support_modes`, empty unless a variant
names one, so the format stays a complete set of fields.

### Deployment

Two reversible migrations ship with the readers, following
`.claude/rules/deployment.md`:

- `AllowSupportVariantsOnExerciseAdditions` widens
  `exercise_additions_requested_variant` so each support variant is accepted
  only with its own kind. Its `down` refuses once a request names one.
- `AddDebuggingStagesToDailyResponses` adds the column. Its `down` refuses
  once a response holds a frozen stage.

Nothing writes either until a later slice, so this release is safe to roll
back until then. Once a later release writes System Design or Debugging
rows, this release is the rollback floor.

This release renders stored System Design and Debugging rows on Today,
the submitted dashboard and History. It does not review a day that holds
one (the grading hooks raise `DormantKindError`), expire a queued Add
request for one (`ExerciseAddition` checks its kind against the offered
kinds on every save), or re-save a stored level or lock for one (Setup
refuses the save while the stored value names the kind). Before rolling
back to this release, run these read-only queries against production. Any
`open_sets`, any queued or running request, or any user counted names
something that will stop working after the rollback. A set is open while
it is unsubmitted or while any of its active sections has no stored review,
since `ResponseReview` keeps a partial review and a retry builds its day
context from every active section, the System Design or Debugging one
included:

```sql
SELECT count(*) AS sets, count(*) FILTER (WHERE r.submitted_at IS NULL OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(COALESCE(e.section_order, to_jsonb(ARRAY(SELECT jsonb_object_keys(e.problem_set))))) AS active(key) WHERE r.ai_review IS NULL OR NOT r.ai_review ? active.key)) AS open_sets FROM daily_exercises e LEFT JOIN daily_responses r ON r.daily_exercise_id = e.id WHERE e.problem_set ?| array['system_design','debugging'];
SELECT status, count(*) FROM exercise_additions WHERE kind IN ('system_design','debugging') GROUP BY status;
SELECT count(*) FROM users WHERE section_kind_levels ?| array['system_design','debugging'] OR locked_section_kinds ?| array['system_design','debugging'];
```
