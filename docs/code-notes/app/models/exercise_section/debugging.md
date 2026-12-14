# app/models/exercise_section/debugging.rb

`ExerciseSection::Debugging` is the "Symptom-first debugging" kind from
CG-01. It is a new kind, separate from Code Review's Bug Hunt mode, with its
own bucket (`debugging`, vocabulary `ConceptVocabulary::DEBUGGING_CONCEPTS`)
and its own history. CG-01.11 registered it; CG-01.13 builds the artifact,
judge, stage lifecycle and grading; CG-01.14 offers it, as
[System Design and Debugging](../../../../decisions/system-design-and-debugging.md)
explains.

- **Offered as a fourth kind** (CG-01.14). It is the last entry in
  `ExerciseSection.fourths`, so it rotates in the `fourth` slot and the
  planner gives it its own track: retention checks, reinforcement and
  drills on the `debugging` bucket, one concept at a time
  (`DailyPlan::FOURTH_SLOT_CAPACITY`). It hides its concept before
  submission, so `DayHosts` leaves the week's featured concept out of its
  vocabulary and a featured Debugging concept waits for the week to turn
  over. `.planning_host?` keeps the base `true`; `day_hosts_spec`'s rule
  (a kind that hides its concept hosts no main-track bucket unless it is a
  fourth) holds because it is a fourth. `.addition_variants` and
  `.standing_variants` are both its support variants, so Add and Setup
  offer Guided and Independent, and `DailyPlan::SupportMode` picks the mode
  as it does for System Design, with no code of its own.

- **The case.** One generation call writes the whole case. The engineer sees
  the title, scenario, symptom and the stage 1 question. Everything else sits
  under `answer_key`: one or two later stages (evidence and prompt), the
  causes, the causal chain, the alternatives and the discriminating
  observations. `ExerciseSection.all_answer_key_fields` already strips
  `answer_key`, so the hidden stages leave with it and the list stays at two
  entries.
- **The boundary.** `.reject_unusable!` bounds the symptom, each hidden
  stage and each key list (`symptom_unusable`, `stages_unusable`,
  `answer_key_incomplete`). The stage count comes from `Stages.count`, which
  needs the stage 1 question, so a case whose count falls outside
  `Stages::COUNT` is refused as `stages_unusable`. `.arrange!` keeps only the
  key fields it knows and deletes provider-written `frozen_stages` and
  `revealed_stages`, which would otherwise read as frozen answers or reach
  the page.
- **Guided and Independent** (CG-01.14). Both use the same case. The mode
  reaches `.generation_guidance`, `.schema_fragment`, `.reject_unusable!` and
  `.arrange!` as `support_mode:`, and `Guided` holds the rest. A Guided case
  adds one hint per stage, about how to investigate and never the cause:
  stage 1's is the public `hint`, and each later one sits beside its stage
  under `answer_key`, so `.visible` reveals it with the stage. A Guided case
  missing a usable hint (at most `Guided::MAX_HINT_LENGTH`) is refused as
  `stages_unusable`; `.arrange!` strips every hint from an Independent case.
- **Stage questions as a scaffold.** A Guided stage's fixed questions come
  from the locale by the stage's role (first, middle, last). The kind sets no
  `default_scaffold`, since `.scaffolded?` reaches every generation prompt
  and ingest's `answer_scaffold` handling. Instead `.scaffold_labels` gives
  the open stage's questions, read from the frozen stages in the section
  data, and the base `.scaffold_template` lays them out. `.label_lines`
  names every role's questions, so the base `.substantive_answer` removes
  them and an untouched scaffold counts as blank whichever stage the
  caller's section data describes (`DailyResponse.normalize_answers` and the
  freeze read the stored section, which has no frozen stages). The questions
  are removed only to decide whether a stage holds an answer: `.answer_for`
  gives each answered stage as stored, questions included, because the
  learner's words often only make sense beside the question they answer
  (owner's decision, 2026-12-11). The grader reads the frozen answers as
  stored too.
- **Judging.** `.judge_variant` is `Judgment`, whose text is
  `DebuggingPrompt`. It sees the key and only keeps or rejects. A judge
  failure drops the section (`.ships_unjudged?` is false), and there is no
  fallback to the ordinary judge.
- **What each stage may show.** `.visible(section, through:)` is the one
  projection for the page, the duck and the duck's explanation request:
  the section without its key, plus the stages up to `through`.
  `DailyExercise#visible_section` supplies `through` from the response's open
  stage. `.context` renders the symptom and revealed stages for
  `SectionContext`, reading each hint through `Stages.hint`, the one rule
  for whether a hint can be shown.
- **Answers.** The open stage's draft is the section's answer string, as for
  every kind. Frozen stages live in `daily_responses.debugging_stages`
  (`DebuggingStages`), and `.with_frozen_stages` merges them into the section
  data that `.answered?`, `.answer_for` and grading read, through the one
  reader `DailyResponse#section_with_stages`. `DailyResponse#section_data`
  stays the stored section, so a comparison with the set's own section
  (`FindingTargetGrade.for`) still matches once a stage is frozen. A section counts as
  answered when the draft or any frozen stage has text beyond its questions, and `.answer_for`
  joins the stages as "Stage N: ...".
- **Grading.** `.review_context` names the support (Guided or
  Independent) and gives the grader the private key and, for
  each stage, the evidence visible when it was answered and the frozen
  answer. A stage never reached is marked ungraded. `.grading_note` credits
  discriminating observations and qualified diagnoses and never rewards a
  guessed cause. There is one grade per section.
- **Findings** (CG-01.14). Eight `FindingCriterion` entries, one per
  concept, each anchored on a quote from the public `symptom`
  (`.finding_artifact?` asks only that the symptom is text). Only an
  Independent section starts a finding, since `.mastery_evidence?` is false
  for Guided and `FindingSource.eligible_section?` reads it; `.finding_host?`
  never reads the mode, because a planted finding reaches
  `DailyPlan::Result#targets?`, which makes the section Independent. A case
  with a finding target must pass this kind's judge and then the finding
  judge (`JudgedGeneration#own_judgment`). `.finding_judge_note` tells the
  finding judge that stage 1 is meant to be underdetermined, and that more
  than one plausible mechanism is intended, so it rejects for a tie only
  when nothing in the symptom favours one. There is no
  immediate attempt (`.immediate_finding?` is false), since a staged case
  does not fit a two-to-five-minute task, so the kind keeps the base empty
  `.finding_shape`, which only that short task reads.
- **Hidden before submission.** The concept, glossary and reference stay
  closed until submission, since the concept names the cause.
  `.reference_opens_before_answer?` takes the section, as the base hook
  does, and ignores it.
