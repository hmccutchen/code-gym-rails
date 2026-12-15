# app/models/exercise_section/system_design.rb

`ExerciseSection::SystemDesign` is the "Design from requirements" kind from
CG-01. CG-01.11 registered it while dormant; CG-01.12 offers it. The full
reasoning is in
[System Design and Debugging](../../../../decisions/system-design-and-debugging.md).

- **Slot.** It is appended to `ExerciseSection.thirds`, so stored layouts
  keep their order and it rotates with the other third-slot kinds.
- **Bucket.** It records under its own language-independent bucket,
  `system_design`, with the vocabulary `ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS`.
  Once offered, the bucket is in `ConceptBucket::LANGUAGE_INDEPENDENT`, so
  Learn, Progress, recognition guides, drills and recall list it.
- **Vocabulary by rung.** `.narrow_vocabulary` leaves out
  `JUNIOR_EXCLUDED_CONCEPTS` (`load_growth`, `migration_path`,
  `consistency_requirements`) at junior, since the junior guidance never
  asks about scale, and with no rung, since the plan passes none and so
  reads the strictest list (`DayHosts`), as Design Comparison's trade-off
  concepts do. The plan therefore never puts those three on a System
  Design section as a target; a mid-level or higher draft can still pick
  them. No concept is added or removed.
- **Shape.** A scenario, `functional_requirements` (2-5),
  `constraints` (2-3) and a one-sentence design objective. The field names
  are not `requirements`, which PR Review already uses for its own list.
  `answer_key` holds `reference_design`, `key_decisions` and, in a Guided
  section, the keyed option of each choice step. `.arrange!` rebuilds the
  first two and hands them to `GuidedSteps.arrange!` as `key:`, which
  stores them beside the step keys and nothing else the provider sent. It is the kind's one
  answer-key field, so every existing strip site hides it before review.
- **Length.** The boundary refuses provider text past a bound, with the
  refusal code of the field it sits in. Requirements, constraints, step
  prompts, options and the synthesis prompt share `MAX_SHORT_TEXT_LENGTH`
  (240 characters, the bound PR Review puts on its own provider-written
  requirement lines, `PrReview::MAX_REQUIREMENT_LENGTH`). The scaffold
  label bound of 80 would refuse lines the fake provider already writes.
  `reference_design` and each step's `why` are grading data and take
  `PlantedKey::MAX_LENGTH`, as other answer keys do.
- **The refusal names the cause.** A list refusal names its field and the
  first failed check, such as `has 4 constraints, needs 2-3` or
  `constraint 1 runs 260 characters, past 240`; the key refusal names
  `reference_design runs 1712 characters, past 1500`, that it is missing,
  or that `answer_key` is not an object. Each measures with the shared
  `GuidedSteps.text_reason`, `.counted` and `.range`, so its wording matches
  a `parts_unusable` reason, and none carries draft text. Each `refuse!`
  names its code in a literal, which `refusal_codes_spec` scans for.
- **Modes.** The planned support mode (`DailyPlan::SupportMode`) reaches
  generation as `support_mode:` and ingest as the boundary check's
  `support_mode:`. An Independent section must arrive without steps; a
  Guided one must arrive with usable steps and a synthesis
  (`GuidedSteps`, with System Design's settings in `SystemDesign::Parts`). A plan that names no mode is held to the
  Independent shape and gets no stamp. The step refusal is the shared
  `GuidedSteps::Kind#reject_unusable_steps!`, so its codes and message
  match Pattern's and Architecture's.
- **Judge.** The ordinary section judge, with task and guidance per mode,
  read from the stored `support_mode` stamp. The task comes from the
  shared `GuidedSteps::Kind#judge_task_for`; `.judge_guidance_for` is its
  own, wrapping the mode line in its solve-first paragraph. It never sees the answer key.
- **Grading.** One grade per section and no new review field, so
  `RUBRIC_VERSION` is unchanged. The review context gives the reference
  design and each choice step's keyed option as hidden grading data. The
  grading note says the reference is one viable design and a different
  defensible design is not a miss. Each keyed option is the sample design's
  choice: a different choice is a miss only when it fails a stated
  requirement or constraint, since nothing checks the key before delivery.
  The page shows the reference, and each keyed option as "The sample design
  chose", only once the section is reviewed. The concept reference starts
  closed in both modes: `.reference_opens_before_answer?(_section)` takes
  the section, as the base hook does, and ignores it.
- **Answers.** An Independent answer is the textarea. A Guided answer is
  `parts:` JSON, read through `StructuredAnswer::Kind` and written by the
  `guided-steps` controller. `answer_for` keeps that stored string,
  since `review_context` decodes it and `FindingTargetGrade` compares it;
  `.answer_in_words` gives prompts the steps and chosen options in words
  (`GuidedSteps.in_words`, through `GuidedSteps::Kind`).
- **Variants.** `system_design_guided` and `system_design_independent` are
  its Add and Setup choices. Setup's Automatic leaves the mode to the rung's
  default.
- **Evidence.** A guided section counts toward completion and workload but
  is not mastery evidence (`.mastery_evidence?`, the base rule in `ExerciseSection`).
- **Findings.** `.finding_host?` is true without reading the mode, and
  `.finding_artifact?` checks only that both lists are lists; Guided work is
  kept out through `.mastery_evidence?`. `.finding_shape` names the fields a
  short finding task needs. See
  [Findings](../../../../decisions/system-design-and-debugging.md#findings).
- **Not yet.** `.recall_context?` keeps its false default, so no System
  Design section becomes a recall question yet.
