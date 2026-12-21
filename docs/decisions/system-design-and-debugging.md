# System Design and Debugging

CG-01 adds two assessed kinds: System Design ("Design from requirements"),
where the learner designs a small system from stated requirements, and
Debugging ("Symptom-first debugging"), where the learner works from a symptom
to its cause through two or three stages of evidence. Each comes in a Guided
and an Independent support mode. The product decisions are the owner's, from
the CG-01 roadmap and the implementation specification of 2026-12-10. This
doc records how the code carries them, one slice at a time.

## System Design (CG-01.12)

CG-01.12 offers System Design. Debugging stayed unoffered until CG-01.14.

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
  one viable reference design and the decisions it turns on. The prompt
  states the length limits for the lists and the reference design (see the
  end of [Guided steps for more kinds](#guided-steps-for-more-kinds-cg-033)).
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
- Originally nothing checked the reference design or the keyed options
  before delivery. CG-06.2 supersedes only the reference design part with
  a [separate check](two-stage-generation.md#private-reference-check-cg-062). Plan §4 gave the judge that check; this is a departure from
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
`GuidedSteps.read` is the one reader of a stored Guided section,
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
  (`ExerciseSection.mastery_evidence?`). `FindingSource.eligible_section?` now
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
grading, and a minimal Today view. The kind stays unoffered in that slice:
`offered?` is false, so it reaches no Add, Setup, planning, scheduling or
Learn surface. The Guided format, the Learn guide, finding criteria,
scheduling and progression are CG-01.14, described in
[Debugging for learners (CG-01.14)](#debugging-for-learners-cg-0114).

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

## Debugging for learners (CG-01.14)

CG-01.14 offers Debugging. The owner approved the decisions below on
2026-12-11. It adds no migration, since the variant check and
`debugging_stages` exist from CG-01.11 and CG-01.13. It changes no
`RUBRIC_VERSION` and no review field.

### Where Debugging is planned

Debugging joins `ExerciseSection.fourths`, appended after the existing fourth
kinds, and hosts its own bucket on the fourth track: retention checks,
reinforcement and drills all read that bucket. `planning_host?` keeps its
base value, true.

The week's featured concept is left out of Debugging's vocabulary through
`DayHosts`, as it is for the other kinds that hide their concept. A featured
Debugging concept waits until the week turns over, under the existing wait
rules in [the weekly featured concept](the-weekly-featured-concept.md). A
featured concept never reaches the fourth track through a Debugging section.

`day_hosts_spec` states one rule: a kind that hides its concept hosts no
main-track bucket unless it is a fourth kind (`fourth?`). Debugging hides
its concept until review, and it is a fourth kind, so the rule holds without
change. Debugging never hosts a main-track bucket; it hosts its own bucket on
the fourth track.

The accepted cost: a drill or a finding the learner started names the cause
category of the case (for example "cache stampede"), since the practice
request carries the concept.

Debugging's bucket is in `ConceptBucket.slice_for` once the kind is offered,
so a due Debugging retention check or a scheduled Debugging finding becomes
a daily recall objective (`RecallObjectives`), like any other bucket's. The
owner confirmed on 2026-12-11 that this is intended. A Debugging section is
still not a recall context (`recall_context?` stays false), so no recall is
offered beside one.

### Guided format

A Guided case is the same case as an Independent one. Each stage gets
sub-prompts the server owns, fixed by the stage's role, and the provider
writes one hint per stage.

- **Sub-prompts by role.** Stage 1: the likely causes, and what to check
  first and why. A middle stage: what the new evidence rules in or out, and
  what is left. The last stage: the cause (or the likely cause and what
  would confirm it), the fix, and how to verify it. The text lives in
  `config/locales/en.yml` under `sections.debugging.guided`, and
  `Debugging::Guided.labels` picks the set by stage number and stage count.
- **One hint per stage,** at most 240 characters
  (`Debugging::Guided::MAX_HINT_LENGTH`), about how to investigate and never
  the cause. A hint that leaks the cause is one of the existing judge
  defects (`stage_one_leaks_cause`, or `evidence_out_of_order` for a later
  stage), so no new defect exists.
- **Where hints sit.** The stage 1 hint is public, a field of the section.
  A later hint sits under `answer_key.stages[n].hint` and
  `Debugging.visible` reveals it with its stage, so the page, the duck and
  the explanation request read a later hint through the same projection as
  the later evidence. A Guided case missing any hint is refused as
  `stages_unusable`; an Independent case has its hints stripped.
- **Support mode reaches the boundary.** `GenerationPrompt`, the schema,
  `reject_unusable!` and `arrange!` take `support_mode:`, and
  `ProblemSetIngest` passes it. `refuse_guided!` and the `ArgumentError` for
  Guided are gone. `DebuggingPrompt` gains one line for Guided only, so every
  Independent prompt snapshot stays byte-identical.
- **An untouched scaffold counts as blank.** The open stage's answer starts
  as the stage's sub-prompt labels, so the learner has a place to write.
  Debugging overrides `scaffold_labels` for the open stage, which the base
  `scaffold_template` lays out, and `label_lines` with every stage role's
  labels, which the base `substantive_answer` strips. The freeze's blank
  check (`DebuggingStages#freeze_open_stage`) and
  `AnswerScaffoldsHelper#answer_starting_value` read through the kind, so
  labels with nothing under them are blank. The labels are stripped only to
  decide that: `answer_for` and `answer_in_words` give each stage as stored,
  labels included, as the grader sees the frozen answers. The owner chose
  on 2026-12-11 to keep the questions, since an answer such as "the gateway"
  means little without "What's left:" above it.
- **No `default_scaffold`.** `ExerciseSection.scaffolded?` is read by
  `GenerationPrompt` and `ProblemSetIngest` to ask the provider for an
  `answer_scaffold`. Debugging's labels are server-owned and change by
  stage, so setting `default_scaffold` would ask the provider for a field
  nothing reads and would fall back to one fixed label list for every stage.
- **The review context** says "Support: Guided" or "Support: Independent",
  so grading knows which sub-prompts the engineer answered. A Guided
  section is not mastery evidence (see [Normal demand](#normal-demand)).

### Default mode

The shared mode rule applies unchanged (see
[Which mode a section gets](#which-mode-a-section-gets)): Guided at junior
until three passing Guided sections in a row, Independent otherwise, and an
Add or a plan target wins as before. No code is new; specs pin the rule for
Debugging.

### Debugging findings

Debugging hosts and resolves findings the way System Design does, with the
differences below. See [Findings](#findings) for the shared design.

- **Eight criteria,** one per concept, each anchored on the case's public
  `symptom` as the artifact quote: `boundary_not_tested` (timing boundary),
  `repeat_not_ruled_out` (duplicate side effect),
  `simultaneous_miss_ignored` (cache stampede), `waiting_not_traced`
  (lock contention), `config_source_unchecked` (stale configuration),
  `limit_not_measured` (resource exhaustion), `input_not_inspected`
  (unexpected input shape) and `dependency_not_isolated` (dependency
  failure). The owner reviews the wording in the PR.
- **Independent only.** `Debugging.finding_host?` and `.finding_artifact?`
  do not read the support mode: the planted finding reaches `Result#targets?`,
  which makes the section Independent. A Guided section hosts and resolves
  nothing.
- **Two judges, in order.** A section with a finding target runs the
  Debugging judge first, then the finding judge, and both must keep it. The
  finding judge alone would pass any case, since `Debugging::Judgment`
  only matches its own key. Each Debugging finding draft or retry therefore
  makes one extra paid judge call. The finding judge sees only public fields
  and the kind's `finding_judge_note`: "stage 1 is meant to be
  underdetermined", so it does not reject a case because the symptom alone
  cannot prove a cause. It also sees the `teaching_note`. The shared
  finding judge rejects when several listed criteria fit equally, and a
  stage 1 symptom often fits more than one mechanism, so the note adds that
  several plausible mechanisms are intended: the judge names the one the
  symptom's details favour, and rejects for a tie only when nothing favours
  one (owner, 2026-12-11). How often a real provider still rejects for a tie
  is unmeasured; no paid run was made.
- **No immediate attempt.** `immediate_finding?` is a new base hook on
  `ExerciseSection`, true by default, and `ImmediateFindingPlan.eligible?`
  reads it. Debugging returns false, so a finding on Debugging is scheduled,
  never attempted on the day of the review.
- **No `finding_shape`.** Only the immediate attempt reads it, and that
  attempt is off, so defining it would be speculative (YAGNI). Add it with
  the first reader.
- **Open question.** `GenerationPrompt.for_finding` asks for an exercise
  "of two to five minutes". That wording fits a staged case poorly. It stays
  as written, since changing it would change every finding prompt snapshot;
  the owner decides whether to reword it.

### Progression and the junior vocabulary

The junior vocabulary is not narrowed (D6): all eight causes stay open at
every level, unlike System Design's `JUNIOR_EXCLUDED_CONCEPTS`. An Independent
section counts for `KindDifficulty`, `LevelSuggestion`, `ConceptMastery` and
`RungLedger`; a Guided one counts for completion and workload only.
`FakeService` always includes a Debugging case in its fake set, with senior
(cache stampede after a deploy) and principal (partial outage from a
migration lock) Independent cases and a Guided case. No spec runs a
negative judge case, since each would cost a paid provider call.

### Retry lines per defect

Three Debugging defects share the `reasoning_failure` principle, whose
retry line is written for a leak. `JudgeVerdict#retry_cause` lets a verdict
name a more specific cause than its principle: `Debugging::Judgment` sets
`"debugging.<defect>"` and `JudgedGeneration` reads `retry_cause` for the
retry reason, both for the draft and inside the retry loop. Outcomes, logs
and `dropped_sections` keep the principle. `RetryReasons` holds six lines,
one per defect, and the retry snapshots live under
`retry_reason_snapshots/debugging.<defect>.txt`. A spec requires a line for
every key in `Debugging::Judgment::DEFECTS`.

Each line restates the defect's `DEFECT_GUIDANCE` in the past tense, as the
principle lines restate the judge prompt. The `stages_unusable` line names
the missing Guided hint, so a retry knows to write one. The Guided judge
files a hint that gives the cause away under `stage_one_leaks_cause` (stage
1) or `evidence_out_of_order` (a later stage), as `DebuggingPrompt::GUIDED_LINE`
says, so those two lines name the hint too.

### Learn

The Debugging bucket is in `ConceptBucket::LANGUAGE_INDEPENDENT` now that
the kind is offered, so Learn lists its concepts, Progress shows the rung of
each, and the bucket gets its own recognition guide. A hand-written lesson,
`debugging_from_symptoms`, is the kind's reasoning guide
(`LearnLessons.for_kind("debugging")`), and the Debugging card links to it
before submission. See [hand-written lessons](hand-written-lessons.md).

### Deployment (CG-01.14)

CG-01.14 adds no migration. It is the first release that writes Debugging
rows from the planner, Add and Setup.

- **Before it ships.** Production must already run CG-01.13 or later on
  web and worker, and nothing is added, saved in Setup or generated until
  both services finish this deploy. Both conditions hold together:
  CG-01.12 cannot grade or render a Debugging section, and a CG-01.13
  service cannot read a Guided Debugging section, a Debugging Add or a
  standing Debugging choice that the other, already updated service wrote.
- **Rollback floor.** Any Debugging section makes CG-01.13 the floor. Any
  Guided Debugging section, queued Debugging Add, standing Debugging choice
  or Debugging finding practice makes CG-01.14 the floor, since earlier
  releases do not know the Guided stage hints or the Debugging variants.
- **Checking before a rollback to CG-01.13.** Run these read-only queries
  against production. A rollback is safe only when the first count is zero,
  the second shows no queued or running request, and the last two counts
  are zero:

```sql
SELECT count(*) FROM daily_exercises e LEFT JOIN daily_responses r ON r.daily_exercise_id = e.id WHERE e.problem_set -> 'debugging' ->> 'support_mode' = 'guided' AND r.submitted_at IS NULL;
SELECT status, count(*) FROM exercise_additions WHERE kind = 'debugging' GROUP BY status;
SELECT count(*) FROM users WHERE section_kind_variants ? 'debugging' OR section_kind_levels ? 'debugging' OR locked_section_kinds ? 'debugging' OR daily_section_kinds ? 'debugging';
SELECT count(*) FROM finding_practices WHERE section_key = 'debugging';
```

  The CG-01.13 check in [Deployment (CG-01.13)](#deployment-cg-0113) still
  applies before a rollback below that release.

## Foundation (CG-01.11)

The foundation ships before anything writes a System Design or Debugging
section. Before it, the code failed on an unknown kind: the page could not
render one, `ConceptBucket` had no vocabulary for its bucket, and mastery
reconciliation refused its section key. Registering both kinds while they
are still dormant removes that risk, and it sets the rollback floor: once a
later release writes rows, rolling back below this release breaks reading
those sets.

### Two kinds registered before they are offered

`ExerciseSection::SystemDesign` and `ExerciseSection::Debugging` are appended
to `ExerciseSection.all`, never inserted, so every stored layout and every
reader that sorts by registry order keeps its order. In this release each
extended `ExerciseSection::Dormant`; CG-01.14 removed that module once both
kinds were offered. While it existed:

- **Not offered.** `.offered?` was false. Every place that lets the learner or
  the planner choose a kind reads `ExerciseSection.offered`, so neither kind
  could be planned, added, chosen in Setup, swapped into the regular pair,
  scheduled for a finding or used as a recall context. Neither was in any
  layout slot.
- **Fails loudly when reached.** The hooks that plan, draft, judge or grade
  the kind raised `ExerciseSection::DormantKindError` until CG-01.12 and
  CG-01.13 defined them (see [How a section exists without being offered](#how-a-section-exists-without-being-offered)).
- **Readers tolerate it.** The page renders the section with the shared
  scenario and question and a textarea answer, History and the review
  render it, and mastery, the rung ledger and account deletion read it like
  any other kind. `SectionKindGuide` and the locale have copy for both.

System Design was offered in CG-01.12, and Debugging in CG-01.14, which
appended it to `ExerciseSection.fourths`.

### Own buckets

Each kind records under its own language-independent bucket (`system_design`,
`debugging`) with its own vocabulary in `ConceptVocabulary`, shared with no
other list. Bug Hunt keeps its own identity under Code Review; the two
Debugging formats never pool evidence. `ConceptBucket.valid_identity?`
accepts both buckets, so stored mastery rows validate.
`ConceptBucket::LANGUAGE_INDEPENDENT` is derived from the offered kinds, so
a bucket joined Learn, Progress, recognition guides and drills when its kind
was offered (System Design in CG-01.12, Debugging in CG-01.14).

The concept lists are a first draft taken from the grading criteria in the
specification (responsibilities, interfaces, state, failure handling,
consistency, growth and migration for System Design; common causes such as a
timing boundary, a duplicated side effect, a cache stampede and lock
contention for Debugging). They were revised before each kind was offered.

### Support modes

`ExerciseSection::SupportModes` gives each kind a Guided and an Independent
variant (`system_design_guided`, `system_design_independent`,
`debugging_guided`, `debugging_independent`). Keys are unique across every
kind. `addition_variants` and `standing_variants` stayed empty for each kind until
its slice (CG-01.12, CG-01.14) offered it.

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
also not mastery evidence for either kind (`ExerciseSection.mastery_evidence?`),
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
one (the grading hooks raised `DormantKindError` before CG-01.13), expire a queued Add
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

## Guided steps for more kinds (CG-03.3)

CG-03.3 gives more kinds the Guided mode System Design has: a few steps,
some of them choices, then a synthesis in the learner's own words. The
owner's answers of 2026-12-13 set the plan:

- Pattern gets Guided steps first, then Architecture, whose steps are
  written only, since an architecture question rarely has one best option.
  Code Review is deferred: its Add request already carries a review type,
  and its bug hunt keeps its own mastery rule.
- A new kind defaults like System Design: Guided at junior, per kind, until
  `GUIDED_PASSES_TO_INDEPENDENT` passing Guided sections in a row.
- Learners reach the new modes through Add and Setup, which needs a
  reversible migration widening `exercise_additions_requested_variant`.
- Each kind gets one paid measurement run of its Guided prompts before it
  is offered.

The work comes in slices:

- **A (CG-03.3.1).** Move System Design's machinery into
  `ExerciseSection::GuidedSteps` and `GuidedSteps::Kind`, with no change in
  behavior. Every prompt snapshot stays byte for byte.
- **B.** Pattern and Architecture get Guided readers and a boundary,
  dormant, with the Add migration.
- **C.** A measurement script and one paid run per kind.
- **D.** Offer both kinds' Guided modes, with Guided at junior by default.

The owner's answers to the first review of slice A (2026-12-14):

- `GuidedSteps.arrange!` stores each choice's key under
  `answer_key.parts` itself, beside the kind's own key fields, so the module
  that reads the key also writes it. A contract spec
  (`guided_steps_contract_spec`) runs over every kind that extends
  `GuidedSteps::Kind`: both step refusals are its own codes, `answer_key` is
  one of its answer-key fields, ingest refuses malformed steps and steps on
  an Independent section, and a stored section is stamped Guided exactly
  when it holds steps.
- Code Review's bug hunt hook calls `super`, so no kind counts a guided
  section as mastery evidence, whichever class answers the hook.
- `SupportModes#guided_default_rungs` stays as a temporary hook. It lets a
  slice B kind return `[]` while it is built and measured; slice D sets
  junior and removes the hook.
- The written-only branch (`Config#choices` false) ships now, ahead of
  Architecture.
- One text bound, `PlantedKey.text_within?`, serves `GuidedSteps::Config`,
  System Design and Debugging.
- `SystemDesign::Parts` drops the aliases nothing read.

### Slice B: Pattern and Architecture, dormant (2026-12-14)

Slice B builds both kinds' Guided readers and boundary and ships the Add
migration, with nothing offered. Both kinds extend
`ExerciseSection::SupportModes` and `GuidedSteps::Kind`, but their
`addition_variants` and `standing_variants` stay empty and
`guided_default_rungs` returns `[]`, so `DailyPlan::SupportMode` plans
Independent at every rung and every new Pattern or Architecture section is
stamped `support_mode: "independent"`. `DailyPlan::SupportMode.standing`
now reads a stored standing choice only when the kind offers it in Setup,
so no stored value can make one Guided either.

- **Pattern's steps.** 3 or 4 steps, each a choice or a short written
  answer, then a synthesis. A choice's keyed option is the sample design's
  choice: a different one is a miss only when it fails a caller, change or
  case the stated problem describes, and the miss reason still forbids "it
  isn't the named pattern". When the concept calls for one findable
  issue, as a meta-skill concept does, the guidance forbids a step that
  names it or points at it, so the meta-skill rule holds in Guided
  sections too. The line makes no claim that every Pattern section holds
  such an issue, since a concept that only asks for a design plants none.
- **Architecture's steps.** Written only (`choices: false`): one step for
  each constraint the scenario states, 2 or 3, asking how the options fare
  against it, then a synthesis that states the decision. The section keeps
  its `options`. Written steps key nothing, so the shared arrange step
  stores no `answer_key` when a kind's config has `choices` false, and
  Architecture declares no answer-key field. `RecallSafety` refuses a kind
  that declares one, and Architecture is the only recall context, so
  declaring it would have ended daily recall on every day.
- **Both.** A Guided schema replaces `answer_scaffold` with the steps, and
  `.scaffold_labels` is empty on a section with steps. The judge task and
  line, review lines and grading sentence come from `GuidedSteps::Kind`
  and appear only for a Guided section, so every Independent prompt and
  page stays byte for byte, and a plan with no mode renders what an
  Independent plan renders. Ingest refuses steps on an Independent section
  (`parts_unexpected`) and unusable steps on a Guided one
  (`parts_unusable`), each with its own `RetryReasons` line. A Guided
  section of either kind is not mastery evidence, holds no rung, feeds no
  level suggestion and starts no finding; `GuidedPasses` counts each kind
  on its own.
- **Page.** Both kinds render `responses/answers/_guided_kind`, the shared
  steps partial plus, once reviewed, each keyed option as the sample's
  choice. Without steps it is the plain textarea, as before.
- **A saved section matches its mode** (owner, review of slice B,
  2026-12-14). `GuidedSteps.arrange!` turns the provider's raw steps into
  the stored Guided shape: the steps, no `answer_scaffold`, and an
  `answer_key` holding only what the server built. No kind keeps an
  `answer_key` the provider sent, so an Independent Pattern or
  Architecture stores none; System Design hands its rebuilt entries in, so
  its stored result is unchanged. The shared prompt line that leaves out
  the scaffold stays as it is.
- **Visible change.** The Independent stamp makes Progress's "Recent
  exercise levels" show "without built-in guidance" for a new Pattern or
  Architecture section, where it showed "not recorded" before.

#### Deployment (slice B)

`AllowPatternAndArchitectureSupportVariants` widens
`exercise_additions_requested_variant` to accept `pattern_guided` and
`pattern_independent` only with `pattern`, and `architecture_guided` and
`architecture_independent` only with `architecture`. It ships a release
ahead of the code that writes them (slice D): nothing in slice B can
write them, since `ExerciseAddition` accepts only offered variants. Its
`down` refuses once a request names one of them.

Rolling back below slice B is safe while nothing is offered: the stamp
`support_mode: "independent"` on a Pattern or Architecture section reads
as Independent, or as no mode, in every earlier reader, and no Guided
section of either kind can exist.

### Slice C: the measurement (2026-12-14)

`script/measure_guided_steps.rb` drafts Guided sections of each kind with
Guided steps that offers no Guided variant yet, read from the kind, so
Pattern and Architecture by default; `--kinds system_design` adds System
Design as a baseline. Sections go across the rungs, each drafted for a
user at that rung with the kind locked there, and across the vocabulary,
on the production retry route, and each runs through `JudgedGeneration`
with its judged retries. It prints counts only: each section's one
outcome (kept first try, kept after retry, kept unjudged, dropped, first
draft refused, first draft failed) for the kind and per rung, boundary
refusals by code, judge verdicts and judge failures by reason, steps,
synthesis, how often the provider still sent `answer_scaffold`, latency
and cost. Every call that writes a usage row is timed, a declined or
cut-off one included. A first draft the boundary refuses fails a
one-section day in production, so it stays out of the kept rate; the run still gives it the
judged retries and reports how many they would have saved, which bears on
whether production should retry there. A prompt the provider
declines counts against its section, as production's judged loop counts
it, and any failure that isn't the reply's own, such as a refused key, a
rate limit, a timeout or the network, stops the run;
the report prints on every exit. The draft user plans neither kind as a
daily kind, so each section gets one judged retry; a learner whose daily
kinds include it gets two. The run steps and what each count means are in
`docs/code-notes/script/guided_steps_measure.md`.

The first slice C run refused all 20 Pattern drafts as `parts_unusable`;
the run recorded only the counts. A $0.31 diagnostic run then drew 4
Pattern drafts, and each had a synthesis of 316 to 386 characters, past
the 240-character `short_text_length` the boundary holds a step's prompt,
each option and the synthesis to. Their step and option counts matched.
The same run's 4 Architecture refusals were not inspected. Architecture's
step count follows its constraint count, so a count mismatch is as likely
a cause there as length. The Guided guidance never stated the limit, so
`GuidedSteps::Generation` now adds one line naming it, and for a kind with
choices the `key_text_length` limit on the hidden "why". Both numbers come
from the kind's `GuidedSteps::Config`, so the prompt and the boundary
cannot disagree. Each Guided kind's `parts_unusable` retry line now names
the same limit, and every Independent prompt stays byte for byte.

A $2.27 re-measure on 2026-12-14 ran 10 sections of each kind. Pattern
kept 9 of 10 on the first try; the boundary refused the tenth for a
synthesis of 255 characters against the 240 the prompt stated. Architecture
had no boundary refusals and kept 9 of 10, but its judge kept 5, edited 1
and rejected 6, all as `reasoning_failure`, and failed 3 times: two
replies were invalid (an edit whose `fields` was not a non-empty object,
and an edit whose only rewrite was a teaching note past its limit) and one
was cut off. The causes: the prompt stated the length limit exactly, so a
draft that ran a little long was refused; each Architecture step asked how
the options fared against one constraint, so the steps filled in the whole
decision, which the shared guidance and the judge line forbid; the Guided
Architecture judge had no guidance on what it may edit; and the
Architecture `reference`, which answers the steps, reached the judge and
the unsubmitted page. The owner decided four changes:

- The Guided prompt asks for `GuidedSteps::Config#short_text_target`, 40
  characters under the limit, while the boundary and the retry line keep
  the limit itself. This changes the live Guided System Design prompt too.
- Each Architecture step asks what one stated constraint requires or rules
  out, without walking through the options, and the synthesis is where the
  learner weighs the options against all the constraints. The step count
  still follows the constraint count.
- A Guided section's judge guidance ends with
  `GuidedSteps::Kind#guided_edit_line`: the prose fields it may reword, the
  teaching note limit, and keep or reject when the issue lies only in a
  step or the synthesis. System Design keeps its own edit sentence, so its
  live judge text is unchanged. The `[judge_fallback]` line now logs a cut-off
  reply's output-token count.
- A Guided Architecture section's `reference` is held until submission: off
  the unsubmitted page, out of the judge's view, and with the concept
  reference starting closed. It stays where it is stored, since moving it
  under `answer_key` would stop daily recall (`RecallSafety`).

The same re-measure refused Guided System Design at the senior and
principal rungs in all 4 sections, on the first draft and on the retry: 6
refusals as `answer_key_incomplete` and 2 as `constraints_unusable`. The
boundary holds each requirement and each constraint to
`SystemDesign::MAX_SHORT_TEXT_LENGTH` and `reference_design` to
`PlantedKey::MAX_LENGTH`, and the prompt stated neither, the same gap the
Guided steps had. The refusals recorded no cause, so whether a reference
design was too long or missing is not known. Three changes follow:

- System Design's shared generation guidance, read by both modes, asks for
  each requirement and constraint within the kind's
  `guided_steps.short_text_target`, the same 40 characters under the
  boundary that a Guided step gets, and for `reference_design` within
  `PlantedKey::MAX_LENGTH`. The reference design gets the limit itself, as
  a step's hidden `why` does: 40 characters is no margin on 1500, and the
  prompt already asks for 4 to 8 sentences. This changes the live
  Independent prompt by that one line.
- Each refusal message names its cause with sizes and never draft text,
  as `GuidedSteps.unusable_reason` does, through the same
  `GuidedSteps.text_reason`, `.counted` and `.range`: for example
  `reference_design runs 1712 characters, past 1500`,
  `has 4 constraints, needs 2-3` or `constraint 2 is missing`. The codes
  are unchanged.
- The `requirements_unusable`, `constraints_unusable` and
  `answer_key_incomplete` retry lines name the limit the boundary holds.

A paid run with the limits stated (PR #988) still refused System Design
drafts: `reference_design` at 1616 and 1503 characters against 1500, and 3
drafts with `has 4 constraints, needs 2-3`. The owner approved two more
prompt changes, each in both modes:

- `reference_design` is asked for at `REFERENCE_DESIGN_TARGET`, 80% of
  `PlantedKey::MAX_LENGTH` (1200 of 1500). The boundary and the
  `answer_key_incomplete` retry line keep 1500. This replaces the earlier
  choice to ask for the limit itself.
- A firm line built from `CONSTRAINT_COUNT`: "Write exactly 2 or 3
  constraints, never more; fold any further limit into one of them or into
  the scenario." Requirements keep the range alone.

`script/measure_guided_steps.rb` now prints each boundary refusal's message
beside its code, for first drafts and retries, so the next run shows the
measured cause without reading draft text.

### Slice D: Pattern and Architecture offered (2026-12-14)

Slice D offers the Guided and Independent modes of Pattern and
Architecture, as System Design and Debugging offer theirs.

- **Add and Setup.** Each kind's `addition_variants` and
  `standing_variants` are its `support_variants`: `pattern_guided`,
  `pattern_independent`, `architecture_guided` and
  `architecture_independent`. Add lists them under their kind, Setup shows
  a "Support for" select with Automatic first, and `ExerciseAddition`,
  `SectionKindSettings` and `DailyPlan::SupportMode.standing` accept them
  because the kind now offers them. The locale has a name and a short line
  for each choice, and a Setup note for each kind in the wording System
  Design's and Debugging's use. No shared code names either kind.
- **Guided at junior by default, per kind.** `DailyPlan::SupportMode`
  applies the rule from [Which mode a section gets](#which-mode-a-section-gets)
  unchanged: an Add request, then Independent for a targeted section, then
  the standing choice, then Guided at junior until
  `GUIDED_PASSES_TO_INDEPENDENT` passing Guided sections of that kind in a
  row (`GuidedPasses` already counted both kinds, which were always
  offered). A learner at any other rung gets Independent on Automatic, as
  before.
- **The hook is gone.** `SupportModes#guided_default_rungs` and the two
  overrides that returned `[]` are removed, as slice A planned.
  `#default_support_mode` reads `GUIDED_RUNGS` itself, so every kind with
  support modes starts Guided at the same rungs, and a kind cannot set its
  own.
- **The held reference moves into `Architecture.visible`** (owner,
  2026-12-14). Slice C held a Guided Architecture section's `reference` back
  in two places, the body partial and `.judge_visible`, while
  `.visible`, and so `DailyExercise#visible_section`, which the duck reads,
  still returned it. `SectionContext` never renders `reference`, so nothing
  reached a prompt, but the rule could drift apart. Now one private method,
  `.without_held_reference`, drops it from both `.visible` and
  `.judge_visible`, and the body partial renders the reference from
  `submitted ? data : kind.visible(data)`, as the Debugging answer partial
  renders its stages.
- **Recall is the recorded exception** (owner, 2026-12-14). `.visible`
  covers the page, the duck and the judge. Daily recall still captures
  today's sections through `ExerciseSection.section_without_answer_keys`
  (`DailyRecallPreparation#public_sections`), so a Guided Architecture
  section's reference is in what it captures. Recall relies on
  `SectionContext` printing no `reference`; moving it onto
  `DailyExercise#visible_section` would also change Debugging's recall
  input. `recall_question_prompt_spec` and `recall_judge_prompt_spec` hold
  that neither recall prompt carries the reference.
- **The section is a required argument.**
  `.reference_opens_before_answer?(section)` used to default the section to
  nil, and Architecture's answer for nil was "opens", the Independent
  answer. A round-1 reviewer flagged the open default. Every kind's hook now
  requires the section, and the one page caller already passed it.

The Guided Architecture prompt text, the judge's edit line and System
Design's own edit sentence are unchanged. A first draft the boundary
refuses still fails a one-section day, with no production retry; the owner
kept both out of this slice.

#### Deployment (slice D)

Slice D adds no migration: the database already accepts the four variants
(`AllowPatternAndArchitectureSupportVariants`, slice B).

- **Before it ships.** Production must run slice B or later on web and
  worker, and nothing is added or saved in Setup until both services finish
  this deploy. A worker still on slice C fails a Pattern or Architecture
  Add whose variant it does not offer, before any planning or provider
  call: `ExerciseAddition.available_choices` leaves the variant out, so
  `PracticeGeneration::Addition.eligible?` is false, `capture` returns nil
  and `GenerateAdditionalExerciseJob#execute` marks the request failed.
  A web service on slice C with a worker on slice D is safe: slice B's
  readers show, answer and grade a Guided Pattern or Architecture section.
- **Rolling back to slice C.** Stored sections and standing choices stay
  readable. Slice C renders, answers and grades a Guided section of either
  kind, and holds a Guided Architecture section's reference back from the
  unsubmitted page and the judge as slice D does. It ignores a standing
  Pattern or Architecture choice, since Setup there offers none, so those
  learners get Independent at every rung until slice D is back; a Setup
  save keeps the stored value. What breaks is a queued or running Add that
  names one of the four variants. Slice C's
  `ExerciseAddition.available_choices` leaves the variant out, so the job
  marks the request failed before any planning or provider call. The
  rollback is safe when the first query below shows no queued or running
  request. The second counts learners whose standing choice slice C would
  ignore.
- **Rolling back below slice B.** Once a Guided Pattern or Architecture
  section exists, slice B is the rollback floor: earlier releases have no
  reader for its steps, so they would show the plain textarea and the
  stored `parts:` answer as raw text. The rollback is safe only when the
  third count is zero. `AllowPatternAndArchitectureSupportVariants`'s
  `down` still refuses while any request names one of the four variants,
  whatever its status, which the first query shows.

```sql
SELECT status, count(*) FROM exercise_additions WHERE requested_variant IN ('pattern_guided','pattern_independent','architecture_guided','architecture_independent') GROUP BY status;
SELECT count(*) FROM users WHERE section_kind_variants ?| array['pattern','architecture'];
SELECT count(*) FROM daily_exercises WHERE problem_set -> 'pattern' ->> 'support_mode' = 'guided' OR problem_set -> 'architecture' ->> 'support_mode' = 'guided';
```


## Guided Code Review (CG-03.4)

CG-03.4 gives Code Review the Guided mode that CG-03.3 gave Pattern and
Architecture. The owner's answers of 2026-12-15 set the plan:

- **Which types.** Every Code Review type gets a Guided mode except Bug
  Hunt: application code, test file, schema review, multi-file and PR
  Review. Bug Hunt is always Independent, since steps would give away its
  one trap.
- **What the steps ask: find, then choose.** Finding the issue is the core
  task in a review, so step 1 is written: the learner says where the
  problem is. Then come a choice about its consequence and a choice about
  the fix, and last a short synthesis in the learner's own words: the
  issue, why it matters and the fix. No step lists candidate issues, since
  that would turn finding into recognizing.
- **PR Review with nothing blocking.** About half of PR Reviews are
  acceptable PRs with no blocking issue. A Guided PR Review keeps that
  case: step 1 asks whether anything blocks merging and where, and the
  consequence and fix choices include a "nothing blocks merging" answer.
- **Where the learner chooses.** Add and Setup already hold the review type
  in Code Review's one variant slot. The learner picks Guided or
  Independent for Code Review in Setup only, or leaves it on Automatic,
  which is Guided at junior until `GUIDED_PASSES_TO_INDEPENDENT` passing
  Guided sections in a row, as for every other kind. Add stays type-only.
- **A format that can't be guided.** A Guided section never lands on a
  format that has no Guided steps. A type the learner chose in Add or Setup
  wins over the mode: when it can't be guided, the section is Independent
  (Bug Hunt always; multi-file and PR Review until slice E). On an
  automatic day the mode wins over the roll: a Guided Code Review rolls
  only formats that have steps, so until slice E it is one file and is
  left out of the PR Review roll. From slice E every format an automatic
  day can roll can be guided, and the limit goes. (Done in E3,
  2026-12-19.)
- **Order of delivery.** The single-file types reuse the step shape
  CG-03.3 built, so they come first. Multi-file and PR Review need their
  own step wording and come last.

The work comes in slices:

- **A.** A refactor with no change in behavior; every prompt snapshot
  stays byte for byte.
  - `GuidedSteps::Kind#arrange_guided_steps!` keeps a planted key: a kind
    that plants one passes the key ingest already cleaned
    (`clean_planted_keys!` runs before `arrange_sections!`), so the step
    keys land under `answer_key.parts` beside `issue`, `why_it_matters`
    and `fix` instead of replacing them.
  - `SupportModes#guided_format?(plan:)`, true for every kind, says
    whether the planned format can be Guided; `DailyPlan::SupportMode`
    plans the section Independent when it says no, before any other input.
- **B.** Guided Code Review for the single-file types, dormant: the config,
  schema, boundary, grading, judge and the demand exclusion, with the
  migration and the Setup storage for the support choice.
  Slice B also builds: the limit on an automatic Guided plan (one file, no
  PR Review roll), which slice E removes; dormancy through
  `CodeReview.guided_format?` answering no for every format until slice D,
  so no rung hook returns; one reader for the planted key that leaves
  `parts` out, used by `ProblemSetIngest#key_note`, `key_sample_drafts` and
  `PrReview.valid_key?`, with a `guided_steps_contract_spec` row that runs
  a full ingest on a kind with a planted key; and the Guided code in its
  own module under `code_review/`. Code Review's variant slot keeps holding
  a type only.
- **C.** One paid measurement run per single-file type. Done on
  2026-12-16 (see "Slice C: the measurement (2026-12-16)").
- **D.** Offer the single-file types' Guided mode, with Guided at junior by
  default, and the docs. Done on 2026-12-16 (see "Slice D: Guided Code
  Review offered (2026-12-16)"). Slice D also does these, recorded in slice B's
  review (2026-12-16):
  - **Reveal after step 1** (the owner's answer of 2026-12-16). On the page
    all steps show at once, so the options for steps 2 and 3 (the
    consequence and the fix) would hint at where the problem is, which
    step 1 asks the learner to find. The page shows steps 2 and 3, and
    gives their options to the duck, only once step 1 has an answer. A
    page rule in the shared Guided steps controller does it, switched on
    by a `GuidedSteps::Config` flag that only Code Review sets; slice B
    records the choice and builds none of it.
  - **The Setup control and its reply.** `ProfileController#preference_state`
    returns `section_kind_support_modes` in the preference reply,
    `MIX_FIELDS` in `exercise_mix_controller.js` names it, and
    `SectionKindSettings#keep_unrendered` keeps it when a save comes from a
    page that doesn't render it.
  - **The measurement script.** `GuidedStepsMeasure.offers_guided?` reads
    the new column's offer (`guided_offered?`), not only the variants, so
    it stops treating Code Review as the kind with nothing offered.
  - **One table spec** ties the five lists that name the settings columns
    (`ProfileUpdate`'s permitted fields, `PracticeGeneration::SETTINGS`,
    `preference_state`, `MIX_FIELDS` and `keep_unrendered`), so a column
    added to one is added to all.
  - **The judge's edits and a failed judge** (slice C's review,
    2026-12-16). The judge gave 17 edit verdicts of 30, almost always
    for `leakage`, and with no Independent run to compare against it is
    not known whether Guided sections leak more. Slice D decides whether
    that rate calls for a prompt change, and whether a Guided single-file
    section should be dropped when its judge fails, as a section with files
    is; today it ships unjudged (`CodeReview.ships_unjudged?`).
- **E.** Multi-file and PR Review, with their own step wording and the
  "nothing blocks merging" case. At the start of slice E, before adding
  to it, extract `ExerciseSection::CodeReview`'s ingest checks and its
  generation and schema text into modules of their own (as `BugHunt::Checks`
  is), since the class sits at its `ClassLength` limit (the owner's answer
  of 2026-12-16: split at slice E, with no `.rubocop_todo.yml` exemption).
  Slice E comes in three parts: E1 builds both formats dormant, E2
  measures them and E3 offers them (see "Slice E: multi-file and PR
  Review (2026-12-16)").

### What slice B built (2026-12-16)

- **The Guided module.** `ExerciseSection::CodeReview::Guided` holds the
  steps' `GuidedSteps::Config` (three parts: a written step, a consequence
  choice and a fix choice, then the synthesis), the generation line, the
  step-order check and the grading line. Ingest refuses a Guided section
  whose step 1 offers options or whose later steps are written, as
  `parts_unusable`, and refuses steps on an Independent section as
  `parts_unexpected`; each has its own `RetryReasons` line. The step keys
  sit under `answer_key.parts`, beside the planted key.
- **Dormancy.** `CodeReview.guided_format?` asks `guided_offered?`, which
  is false until slice D, so `DailyPlan::SupportMode` plans every Code
  Review section Independent and no Guided line reaches a live prompt.
  Specs turn the seam on to drive the Guided path. Every Code Review
  section is now stamped `support_mode: "independent"`, which Progress
  reads as "without built-in guidance" in place of "not recorded".
- **Storage.** The standing choice is the new column
  `users.section_kind_support_modes`, holding the mode (`guided` or
  `independent`) for a kind whose variant slot holds something else
  (`ExerciseSection.support_choice_apart?`). `SectionKindSettings` checks
  it, `ProfileUpdate` accepts it, and `SupportMode.standing` reads it from
  the captured settings. Setup shows no control until slice D.
- **The automatic limit.** On a Guided plan whose type was not chosen,
  `select_delivery_variant` rolls only one file, so a Guided automatic
  day never lands multi-file or PR Review. Slice E removes it.
- **The planted-key reader.** `PlantedKey.read` returns the key without
  `parts`. Besides the callers the plan named, the quote tally and the
  key sheet and triage scripts read through it.
- **Judging and demand.** Code Review routes its own judge task and
  guidance: files to `MultiFile`, a Guided section to `GuidedSteps`,
  otherwise the kind's hooks. `CodeReview.demand_supported?` is false for
  a Guided section.
- **Review round 1 (2026-12-16).** The shared Guided prompt lines assumed
  steps chosen per exercise that must not add up to the whole answer, which
  Code Review's fixed steps do by design. `GuidedSteps::Config#step_order`
  now states Code Review's order once (`CodeReview::Guided::STEP_ORDER`),
  and its generation lines, schema example, order check, judge line and
  `parts_unusable` retry line are built from it; its judge line says steps
  2 and 3 name the consequence and the fix by design, and only the prose
  fields and step 1 must not name where the issue is. The shared retry line
  also names the hidden "why" limit for a kind with choices. Every planted
  key reader now goes through `PlantedKey.read` (or `.read!`), with a
  convention spec behind it.

### Slice C: the measurement (2026-12-16)

`script/measure_guided_steps.rb --kinds code_review --review-type TYPE`
pins every section to one single-file type on one file, through the plan's
requested variant, so `DailyPlan::CodeReviewFormat` builds the real format;
the forced plan sets `support_modes` to Guided, so the prompt, ingest and
judge take the Guided path while `guided_offered?` is still false. The
owner approved one paid run of 10 sections per type, across the four rungs.

| Type | Kept | First try | After retry | Unjudged | Judge keep / edit / reject | Cost |
| --- | --- | --- | --- | --- | --- | --- |
| `application_code` | 10 of 10 | 10 | 0 | 0 | 3 / 7 / 0 | $1.16 |
| `test_file` | 10 of 10 | 9 | 1 | 0 | 4 / 6 / 1 | $1.29 |
| `schema_review` | 9 of 9 | 8 | 0 | 1 | 5 / 4 / 0 | $1.18 |

- **Concepts.** The first `schema_review` run ($1.19, 10 of 10 kept) drew
  its fixed concepts from the general Rails list, not the data-modeling
  list its prompt names, because the script left out the plan's mode when
  it picked them. Its numbers are left out; the row above is the re-run,
  after the fix, which drew all five data-modeling concepts, `unsafe_migration`
  included. `application_code` and `test_file` drew `n_plus_one` through
  `query_objects`, which are in their own vocabulary, so their rows stand;
  `test_file` drew neither `over_mocking` nor
  `testing_implementation_not_behavior`. The review also found that the
  shared concept rotation skipped every fifth concept, and it now reaches
  every concept at every rung.
- **What was refused.** In the `schema_review` re-run the boundary refused
  one first draft as `parts_unusable` (its step 3 "why" ran 1616
  characters, past 1500). The script still sent it through the judged
  retries, which kept it, and billed those calls; the report counts it as
  "first draft refused, saved by a judged retry" and leaves it out of the
  kept rate, so 9 of 9 counts only first drafts the boundary accepted. One
  judge reply was
  invalid, so that section was kept unjudged. `test_file`'s one rejection
  was `scope_mismatch`; its judged retry, on the same concept, was kept.
- **Shape.** Every kept section had three steps (one written, two choices)
  and a synthesis, and no reply sent `answer_scaffold`.
- **Edits.** The judge gave 17 edit verdicts of 30, with 29
  `leakage` issues; the tally counts issues by type, not sections. There is
  no Independent run to compare against. By design the step 2 and 3
  options name the consequence and the fix, so they hint at step 1's
  answer; slice D's reveal after step 1 answers that.
- **Grounding.** An `application_code` or `schema_review` section is
  grounded in a `RealSource` excerpt on a 35% roll, and the draft user has
  no history, so a grounded section always gets the pool's first usable
  excerpt. The first runs didn't record how many were grounded; in the
  `schema_review` re-run 1 of 10 was, on the push subscriptions migration.
- **Cost.** $4.82 in all, the withdrawn $1.19 run included.

### Slice D: Guided Code Review offered (2026-12-16)

Slice D offers the Guided and Independent modes of single-file Code Review
(application code, test file and schema review). Multi-file and PR Review
stay Independent until slice E. (Superseded in E3, 2026-12-19: both
are offered Guided.)

- **The offer is on.** `CodeReview::Guided#guided_offered?` only ever
  answered one way once offered, so it is gone, and `.guided_format?`
  decides alone: no to Bug Hunt and to a chosen multi-file or PR Review
  type, yes otherwise. `DailyPlan::SupportMode` applies the shared rule
  unchanged: an Add request (Add offers none for Code Review), then
  Independent for a targeted section, then the standing choice, then
  Guided at junior until `GUIDED_PASSES_TO_INDEPENDENT` passing Guided
  sections in a row. On an automatic day where Guided applies, the plan
  still rolls one file and no PR Review, as slice B built.
- **Setup only.** Setup's Exercise mix shows a "Support for Code Review"
  select under the type select, with Automatic first, then "Code Review,
  guided" and "Code Review, on your own", and a note in the wording the
  other kinds' notes use. The partial (`api_keys/_kind_support_control`)
  renders for any kind whose `.support_choice_apart?` is true, so no
  shared code names Code Review. `ProfileController#preference_state`
  returns `section_kind_support_modes`, `exercise_mix_controller.js` posts
  it as one of `MIX_FIELDS` and puts it back from a 409 or track reply, and
  `SectionKindSettings#keep_unrendered` merges back a stored mode for a
  kind the page shows no select for. Add stays type-only.
- **One table spec.** `exercise_mix_columns_spec` ties the lists naming the
  settings columns: `MIX_FIELDS` equals `ProfileUpdate::PREFERENCE_KEYS`;
  `PracticeGeneration::SETTINGS`, `SectionKindSettings::FIELDS` and the
  preference reply each hold every one; and `keep_unrendered` treats each
  column as its table row says, keeping a hidden kind's entry or passing a
  level or lock through.
- **Reveal after step 1** (owner, 2026-12-16). `GuidedSteps::Config` has a
  `reveal_after_first` flag, and only Code Review sets it. While step 1 has
  no saved answer, `GuidedSteps.visible` drops steps 2 and 3 from what
  `GuidedSteps::Kind#visible` returns, so `DailyExercise#visible_section`,
  which now passes the response's saved answer, never gives the duck their
  options. The page renders the same steps `hidden` from
  `GuidedSteps.reveal`, with a line saying the next steps appear once
  step 1 has an answer, and the shared steps controller shows them as soon
  as step 1 has text. The synthesis is never held. After submission every
  step shows. `GuidedSteps.reveal` is the one statement of the rule: it
  returns the lead step's id, the steps that can be held and the steps held
  now, and both `GuidedSteps.visible` and the steps partial read it.
- **A page rule, by the owner's choice.** The steps controller repeats one
  check, "step 1 is not blank", on each edit, so the steps appear without a
  round trip. This departs from "the server decides; the page shows its
  answer" (`.claude/rules/patterns.md`), which the owner chose for the
  shared steps controller. The page reads typed text and the duck reads the
  saved answer, so the duck can lag the page by one autosave.
- **A nudge, not a lock.** Any character in step 1 reveals the steps, and
  step 1 stays editable afterwards. The steps are in the page's HTML from
  the first render, and the judge and grading read every step, so the hold
  paces the learner and is not an isolation boundary.
- **Recall reads the held steps** (owner, 2026-12-16). Recall captures
  sections through `.section_without_answer_keys`, not `visible_section`,
  so its question writer also reads a Guided Code Review's steps 2 and 3.
  It reads the section only to stay away from it, runs before any answer
  exists and never shows the steps to the learner, so this is recorded as
  an exception rather than changed.
- **The duck's step numbers** (owner, 2026-12-16). Before step 1 is saved,
  the duck sees step 1 and the synthesis and numbers them as it sees them,
  so it calls the synthesis "Part 2" while the page calls it "Step 4". The
  owner accepted this.
- **An Automatic junior gets one file** (owner, 2026-12-16). While Guided
  applies, an Automatic junior's Code Review rolls no multi-file or PR
  Review day. A waiting practice finding therefore no longer waits for a PR
  Review day: it lands on the one-file review, and the target makes that
  section Independent. The owner kept this as built, and Setup's note stays
  as it is.
- **The measurement script.** `GuidedStepsMeasure.offers_guided?` reads
  the support select's offer for a kind whose choice sits apart from its
  type, so Code Review now counts as offered. Every kind with Guided steps
  offers it, so the script refuses to run without `--kinds`.

Two owner decisions of 2026-12-16 settle slice C's open question about the
judge:

- **Tighten the prompt.** The judge edited 17 of the 30 Guided sections in
  slice C's paid run, almost always for `leakage`: prose that pointed at
  where the issue is. The judge already fixes that before a section ships,
  but each edit costs a second judge call and rewrites the generated
  prose. Each rule is stated once. Step 1's own rule, on the `where` role
  in `STEP_ORDER`, says it never names, quotes or points at the line or
  construct that holds the issue, and never lists candidate issues. The
  Guided generation guidance adds one line, built from `.prose_fields` and
  `STEP_ORDER`: the scenario, question and teaching note never name, quote
  or point at that line or construct, since step 1 asks the learner to find
  it. Only the Guided prompt changes; the Independent snapshots are byte for
  byte, and `generation_user__code_review__guided` takes both lines. Whether the edit
  rate falls is not measured; a later paid run can count it.
- **Drop on judge failure.** One Guided section of 10 in the `schema_review`
  run shipped unjudged after an invalid judge reply. Given the leak rate,
  an unchecked Guided section is likely to point at its own answer, so
  `CodeReview.ships_unjudged?` is now false for a Guided section, as for a
  section with files. The judged loop drops it, and a one-section day
  fails into the existing retry flow (`AllSectionsRejectedError`).

Some specs moved with the default. A junior on Automatic now gets a Guided
Code Review, which rolled no PR Review until E3 (2026-12-19), so the specs that expect the PR
Review roll at every level now use an Independent review, the specs
that drafted a canned Independent Code Review for a junior now use a
mid-level learner, and the system specs that type into the plain Code
Review answer box give their learner a standing Independent choice
(`create_fake_provider_user(code_review_support: "independent")`). A new spec in `scheduled_finding_generation_spec` holds
what happens to an automatic junior with a waiting finding: the Guided
default keeps PR Review off the roll, so the finding is planted on the one
file, and the target makes that section Independent.

#### Deployment (slice D)

Slice D adds no migration: `users.section_kind_support_modes` exists since
slice B (`AddSectionKindSupportModesToUsers`).

- **Before it ships.** Production must run slice B or later on web and
  worker. Railway deploys both together. A web service on slice D with a
  worker on slice C is safe: Setup saves a mode, which the worker ignores,
  and every Code Review section stays Independent. A web service on slice C
  with a worker on slice D renders a Guided section with every step shown
  at once and gives the duck every option, since slice C has no reveal;
  that lasts only until web finishes its deploy.
- **Rolling back to slice C.** Stored sections and standing modes stay
  readable. Slice C renders, answers and grades a Guided Code Review
  section, but shows all its steps at once and lets the duck read every
  option. It ignores the standing mode, since `guided_offered?` is false
  there, so every new Code Review section is Independent until slice D is
  back; a Setup save on slice C posts no `section_kind_support_modes`, so
  the stored value stays. No queued job names a Code Review support mode,
  since Add offers none. The first query below counts the learners whose
  standing mode slice C would ignore, and the second the Guided Code Review
  sections a rollback would show without the reveal.
- **Rolling back below slice B.** Once a Guided Code Review section exists,
  slice B is the rollback floor, as it is for Pattern and Architecture:
  earlier releases have no reader for its steps. The migration's `down`
  refuses once a learner has saved a mode, which the first query shows.

```sql
SELECT section_kind_support_modes ->> 'code_review' AS mode, count(*) FROM users WHERE section_kind_support_modes ? 'code_review' GROUP BY 1;
SELECT count(*) FROM daily_exercises WHERE problem_set -> 'code_review' ->> 'support_mode' = 'guided';
```

### Slice E: multi-file and PR Review (2026-12-16)

Slice E gives multi-file and PR Review their own Guided steps. The owner's
answers of 2026-12-16 split it in three:

- **E1, the build, dormant. Done.** Code Review's ingest checks and its
  generation and schema text moved into `CodeReview::Checks` and
  `CodeReview::Generation`. Guided multi-file and Guided PR Review are
  built: prompt, schema, ingest, stored keys, judge, grading and page.
  `CodeReview.guided_format?` still answers no for a chosen multi-file or
  PR Review type, and the automatic limit (one file, no PR Review roll on
  a Guided day) stayed, so no learner got either format Guided until E3. Specs
  drive the Guided path by passing `support_modes` directly, and
  `script/measure_guided_steps.rb --review-type` now takes `multi_file`
  and `pr_review`.
- **E2, the paid measurement. Run, with three PR Review reruns.**
  About 10 Guided sections of each format, run with the owner's key, as
  slice C did for the single-file types. Multi-file passed. PR Review kept
  none in the first run, and the first run's and each rerun's counts are
  in the subsections named here: "PR Review limits stated in the prompt
  (2026-12-16)", "PR Review judge agreement (2026-12-16)", "PR Review
  judge's own results (2026-12-17)" and "The third rerun, on OpenAI
  (2026-12-19)" below.
- **E3, the offer. Done (2026-12-19).** The owner approved it after
  reading the third rerun. `.guided_format?` now says yes to every type
  but Bug Hunt, chosen or rolled. The automatic limit is gone:
  `CodeReview.select_delivery_variant` rolls a Guided automatic day as it
  rolls an Independent one, so the day can land multi-file or PR Review
  and gets that format's steps. On Automatic only a junior is Guided by
  default, and a junior's multi-file range is one file, so a junior can
  land a Guided PR Review; Guided steps worded for files come from a
  standing Guided choice in Setup at mid-level and up. Setup's note now
  names Bug Hunt alone as always done on your own. The slice D decision
  "An Automatic junior gets one file" ends with the limit: a junior's
  waiting practice finding again waits for a day whose roll lands one
  file, as at every other level (`DailyPlan::FindingOpportunity`). Since
  2026-12-21 no level waits: the roll gives way on the day the finding is
  planted (`docs/decisions/multi-file-code-review.md`, "Every level").
  `CodeReview.steps_built_types` and `.steps_built?`, which only the
  measurement script read, are removed, since `.guided_format?` gives the
  same answer; `.stepped_format?`, `.stepped_roll` and `STEPPED_MODES`,
  left with no reader, went with them. Before the offer, the plan was to check
  that a Guided PR Review's step 2 option agrees with what the code does:
  no judge sees it, and since "PR Review judge agreement (2026-12-16)" a
  key whose results are wrong can still be kept. Since "PR Review judge's
  own results (2026-12-17)" an acceptable keep also passes when the
  judge's own two results differ, so E3 read the third rerun's count of
  kept acceptable replies whose results differ in meaning. "The third
  rerun, on OpenAI (2026-12-19)" found none, and step 2's keyed option
  agreed with the judge's reading of the code in all 4 kept Guided
  sections.

The owner's four decisions of 2026-12-16:

- **Measure both before the offer.** Building goes ahead either way and
  stays switched off until E3 (done 2026-12-19); E2 measures multi-file and PR Review
  separately.
- **The PR Review judge sees step 1 and the synthesis prompt only.** The
  judge solves the PR blind and compares its verdict with the key. Steps 2
  and 3 offer the consequence and the fix, and a "nothing blocks merging"
  answer, so their options would tell the judge what to look for.
  `PrReviewPrompt.judge` adds step 1's prompt and the synthesis prompt after
  the artifact, never the options, and the judge rejects a section whose
  step 1 or synthesis prompt hints whether the change is acceptable or
  flawed.
- **Two fixed phrases.** Step 2 always offers "Nothing: it meets every
  requirement" and step 3 "Approve: nothing blocks merging", each exactly
  once, as the best option exactly when the target case is acceptable.
  Fixed wording lets ingest check them against the PR's real verdict: a
  step that leaves its phrase out, changes it, offers it twice or places it
  wrongly is refused as `pr_review_steps_mismatch`, with its own retry
  line. The comparison trims whitespace and is otherwise exact.
- **A multi-file step 1 that names the file.** The judge catches it, as it
  does a single-file step 1 that points at the line; ingest adds no check.

The owner's answers in round 1 of review (PR #1014, 2026-12-16):

- **Steps 2 and 3 stay neutral too.** The judge never sees the choice
  steps, so nothing checked their prompts, and a step 2 such as "What goes
  wrong when an empty list reaches `available?`" would tell the learner
  there is a problem and where. Each choice role now carries the rule step
  1 has: its prompt reads the same whether or not anything blocks merging,
  and never names, quotes or points at a file, line or construct. The
  judge still sees step 1 and the synthesis prompt only.
- **Sample choices only when graded.** After review a Guided section shows
  each step's keyed option and its reason. A Guided PR Review shows them
  only when its review carries a grade; when the grade was withheld,
  because the grader's case disagreed with the key or the section could
  not be graded, the page shows neither, as an Independent PR Review never
  shows its key. Built in E1 (`GuidedSteps::Kind#samples_shown?`), though
  no learner can reach it before E3.
- **Refusals name no case.** A misplaced fixed phrase is refused with a
  message that reads the same whichever case was requested, since refusals
  reach the log before review.

What E1 built for PR Review (`PrReview::Guided`):

- **The steps.** Step 1 is written: whether anything blocks merging and,
  if so, where. It reads the same for an acceptable or a flawed change.
  Step 2 is a choice about what goes wrong against the requirements, if
  anything; step 3 a choice about what the review should ask for; then the
  synthesis. The shape, lengths and reveal after step 1 are Code Review's.
  The prompt has its own steps line, since Code Review's names `issue`,
  `why_it_matters` and `fix`, which a PR Review key doesn't have.
- **Grading.** `PrReview::Grading.gradable?` reads whether the section is
  Guided before it drops the server stamps, so stored steps no longer make
  it ungradable. The grader gets the learner's answers in words, with no
  key, and one line: choosing step 3's approve phrase is an approval, and
  choosing a step 3 option that names a blocker is a request for changes.
- **The page.** A Guided PR Review shows `sections.pr_review.guided_instructions`
  in place of the Independent instructions, which ask for Approve, Comment
  or Request changes in one answer.

#### PR Review limits stated in the prompt (2026-12-16)

E2 ran on Ruby with 10 sections of each format. Multi-file kept 10 of 10
on the first try, for $1.42. PR Review kept 0 of 10, for $2.81: 9 first
drafts were refused at the boundary and the tenth was dropped. Across the
drafts and their retries the refusals were `pr_review_key_invalid` 14
times, `pr_review_artifact_invalid` 5, `pr_review_changed_lines_unresolved`
5 and `file_too_long` once.

The cause was the ingest checks, which enforce limits the generation
prompt never stated: the reason at most 400 characters, each behavior
result at most 80, the scenario 400, the question 300, each requirement
240, the requirement number an integer, one or two evidence entries, a key
with exactly its four fields, each evidence quote one whole line of the
code, and no field beyond the schema. Breaking each limit by hand
reproduced every refusal code from the run. One check was also stricter
than it meant to be: ingest re-indents the code before checking it, so an
evidence quote copied from the provider's own layout (`{|s| s[:open]}`) no
longer matched the formatted line (`{ |s| s[:open] }`). None of this is
Guided-specific, so live Independent PR Reviews could fail the same way; a
read of production's logs found no PR Review refusal either way.

The owner's decisions of 2026-12-16:

- **State every limit in the prompt.** `PrReview::Generation` states each
  limit the checks enforce, for Independent and Guided PR Review alike,
  read from the constant or range the check uses (`MAX_*_LENGTH`,
  `REQUIREMENT_COUNT`, `EVIDENCE_COUNT`, `KEY_FIELDS`, `BEHAVIOR_FIELDS`,
  `PATH_EXAMPLE`, which `PATH_PATTERN` accepts), so a changed limit changes
  the prompt. The review below replaced the exact prose limits with an 80%
  target.
- **Evidence quotes ignore spacing.** They resolve through `KeyQuote.line`,
  the rule changed-line quotes already used, so re-indenting can't break a
  correct key. A quote of part of a line is still refused.
- **The retry names the failed check.** The context and key checks return
  a failure name from `PrReview::FAILURES` instead of only true or false.
  The refusal carries it, its message ends with it, and the retry's cause
  becomes `code.failure`, whose `RetryReasons` line names the check and its
  limit. No line names a case, so a refusal reads the same whichever case
  was requested.
- **The measurement keeps what fired.** `--out` saves each refused draft
  and its failed check, and `--support independent` measures Independent
  PR Review in the same run style.
- **A rerun once this merges.** About 5 Independent and 5 Guided PR
  Reviews, pre-approved with the same key; E3 waits on it. (Run; E3 done
  2026-12-19.)

Review of the change (PR #1015) found that stating each limit exactly
repeated a mistake this doc records twice: Guided steps ran 255 characters
against a stated 240, and `reference_design` 1616 and 1503 against a stated
1500. The owner's further decisions of 2026-12-16:

- **Ask for 80%, check the limit.** Each prose limit is asked for at
  `PrReview.prose_target`, 80% of the constant (`PROSE_TARGET_SHARE`, the
  share `REFERENCE_DESIGN_TARGET` uses): the scenario and the reason 320,
  the question 240, each requirement 192 and each behavior result 64. The
  checks and the retry lines keep 400, 300, 240 and 80. Copied text keeps
  its real limit, since a provider cannot shorten it: an evidence quote
  240 and a file path `CodeReview::MAX_PATH_LENGTH`.
- **The judge and the grader are told their limits.** The judge's reply
  passes the same one-line and length checks (`PrReview::Judgment.parse`),
  and a reply that fails one drops the section with no retry, since a PR
  Review never ships unjudged; the grader's three feedback fields are
  held to `MAX_REASON_LENGTH` (`PrReview::Grading.parse`). `PrReviewPrompt`
  now states each from the same constants and the same 80% rule: the
  reason, a rejection's evidence and each issue's evidence 320, an edited
  scenario 320 and question 240 (`Judgment::EDIT_LIMITS`), each behavior
  result 64 as a JSON string, a quoted line 240, and each feedback field
  320, all on one line.
- **The path rule is stated.** `PrReview::PATH_RULE`, beside
  `PATH_PATTERN`, says what the pattern holds, and both the schema line
  and the `files_invalid` retry line read it.
- **A rerun says why the judge lost a section.** `--out` lists each
  section's judge passes, and for a dropped section the draft the judge saw
  and its parsed reply. `PrReview::Judgment` still raised one message per
  check group, since the owner chose to change the script only; the
  rerun below changed that.

#### PR Review judge agreement (2026-12-16)

The rerun after PR #1015 cost $1.93. Independent: 5 sections, 3 kept (2
on the first try, 1 after a retry) and 2 dropped, for $0.65. The boundary
refused 1 draft (`key_fields_wrong`, a draft with no key; its retry was
kept). The judge's passes were 7 keeps and 1 unreadable reply. Guided: 5
sections, none kept, for $1.28. The boundary refused none. The judge's
passes were 10 keeps, 2 rejections (`reasoning_failure`) and 1 unreadable
reply. Ingest was fixed: 1 refusal in 22 drafts, against 29 refused drafts
in E2.

The new bottleneck was the check that a judge's keep agrees with the key.
It required the judge's behavior results to equal the key's character for
character. All 10 Guided keeps agreed with the key on the case, the
requirement number and an evidence line, and differed only in how the
results were worded (`<= 2 SQL queries` against `<= 2 queries`). One
Independent section was dropped the same way: its 3 keeps agreed on the
case and an evidence line, and only once did the results really disagree
(3 books against 4). The other Independent drop was an unreadable judge
reply whose message named no check.

The owner's decisions of 2026-12-16:

- **Agreement drops the wording match.** `PrReview::Judgment.matches_key?`
  agrees when the case matches, the behavior's requirement number matches
  (`PrReview.behavior_requirement`), and, for a blocker, at least one
  evidence line is shared. The judge's expected and observed results still
  pass the shape and length checks (`behavior_check`), but are not compared
  with the key's. (Since 2026-12-17 an acceptable keep agrees on the case
  alone and the reply's results meet no case rule; see the next
  subsection.) The edit's confirming keep is held to the same rule. A
  real disagreement on the result, like 3 books against 4, now passes when
  the case, requirement and evidence agree. Grading is unchanged: the
  grader traces the code itself, and its private cross-check is the key's
  case and evidence only, so nothing reads the key's results after the
  judge. At that date an acceptable key and an acceptable reply both had
  to name requirement 1, so a keep agreed on the case alone. A Guided
  section's step 2 option and its "why" are written to agree with the key
  and are not shown to the blind judge, so a wrong key result would show
  there as the sample choice after a graded review; E3 checks this before
  the offer. (Checked; E3 done 2026-12-19.)
- **An unreadable judge reply names its check.** `PrReview.assessment_failure`
  runs the case, evidence and behavior checks the key uses and answers a
  `PrReview::FAILURES` name, and the judge's "invalid or ungrounded PR
  Review assessment" message ends with it in parentheses, as a boundary
  refusal does. The `[judge_fallback]` log and the script's pass detail
  carry it. The message holds no key or reply text.
- **Another rerun after this merges.** About 5 Independent and 5 Guided PR
  Reviews with the same key, capped lower than before. The measurement
  script now keeps the judge's reply on a kept section's passes, so the
  rerun can count kept sections whose results disagree with the key's.

#### PR Review judge's own results (2026-12-17)

The rerun after PR #1016 cost $0.94. Independent: 5 sections, 4 kept on the
first try and 1 dropped, for $0.38. Guided: 5 sections, 1 kept and 4
dropped, for $0.56. The boundary refused no draft in either batch. Every
drop ended the same way: the judge's acceptable reply failed the case rule
its reply was still held to, requirement 1 with identical expected and
observed results (`behavior_case_mismatch`). The judge wrote the same
result two ways, such as "1 signing-key query for 50 events" and "1 query,
nil memoized", and one reply also named requirement 2. No kept section had
a real disagreement with the key's result.

The owner's decision of 2026-12-17 ("Loosen judge check": an acceptable
reply's two results need only be well formed, and the key keeps its strict
check), with two additions the owner confirmed the same day, marked below:

- **The case rule holds the key only.** `PrReview.key_failure` runs the
  shared checks and then the case rule (`behavior_case_failure`): an
  acceptable key names requirement 1 with identical results, and a flawed
  key gives two different results. A judge's reply keeps only the shape
  checks: the behavior's fields, a requirement within the list, and each
  result a short line (`behavior_fields_wrong`,
  `behavior_requirement_invalid`, `behavior_outcome_unusable`).
- **An acceptable keep agrees on the case alone (an addition the owner
  confirmed).**
  `PrReview::Judgment.matches_key?` no longer compares an acceptable
  reply's requirement number, since the reply may name any requirement the
  change meets. A flawed keep still needs the key's requirement number and
  one shared evidence line.
- **A flawed reply with identical results is no longer refused (an
  addition the owner confirmed).** The case is what the judge decides, and
  its agreement with the key rests on the requirement and the evidence
  line, so two identical results in a flawed reply say nothing the
  agreement check reads.
- **Nothing else changes.** No prompt text changes (`BEHAVIOR_GUIDANCE`
  still asks for matching results on an acceptable change), the key's
  checks and grading are unchanged, and the Guided offer still waits for
  E3. (E3 done 2026-12-19.)
- **The third rerun reads each kept acceptable reply.** The code no longer
  notices an acceptable reply whose two results differ. For each kept
  acceptable section, read the judge's stored reply and count the replies
  whose expected and observed results differ in meaning, such as 429
  against 500, and the replies naming a requirement other than 1. The five
  replies dropped in this rerun each stated one result two ways:
  - `1 signing-key query for 50 events` and `1 query, nil memoized via
    defined?`
  - `3 queries for 50 overdue checkouts` and `3 queries (checkouts,
    members, books)`
  - `copy status stays "available" after loan failure` and `status update
    rolled back; stays "available"`
  - `1 SigningSecret query, headers {}` and `1 query, headers {}`
  - `renewal on cutoff excluded` and `renews_on < cutoff excludes it`, the
    one reply that named requirement 2

#### The third rerun, on OpenAI (2026-12-19)

The owner ran the third rerun on an OpenAI key with `gpt-6.2-sol` drafting
and judging (`--model`, PR #1022), under a $5 cap, so it measures OpenAI's
judge, not the Claude default the earlier runs measured. It cost $0.56 by
unconfirmed list prices. A one-off wrapper outside the repository skipped
the section-level cap check, since one section's honest worst case on this
model is about $5, and kept the per-call check, so spending could not pass
the cap.

- **Guided:** 5 sections, 3 kept on the first try, 1 kept after a retry
  (the judge rejected a synthesis prompt that pointed at "both files"), and
  1 first draft refused at the boundary, which no retry saved
  (`pr_review_changed_lines_unresolved`, 4 times across the section's
  drafts). $0.35.
- **Independent:** 5 sections, 4 kept on the first try and 1 first draft
  refused (the same check), which a judged retry would have saved. $0.21.
- **What E3 reads.** Of the kept acceptable replies, none gave two results
  that differ in meaning, and none named a requirement other than 1. Every
  kept flawed reply matched the key's requirement and results. In all 4
  kept Guided sections, step 2's keyed option agreed with the judge's own
  reading of the code.
- **Against the Claude run of 2026-12-17.** No section was dropped for a
  judge reply's wording; Guided kept 4 of 4 usable sections where Claude kept
  1 of 5. The sample is small (3 acceptable keeps) and on another provider,
  so whether this clears E3 was the owner's call; the owner approved E3
  on 2026-12-19.
