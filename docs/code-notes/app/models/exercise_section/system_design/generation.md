# app/models/exercise_section/system_design/generation.rb

The text System Design adds to the generation prompt, kept beside the kind
as PR Review's generation text is.

- **Shared lines.** A short scenario, functional requirements,
  constraints with real numbers or limits, one design objective, and a
  hidden `answer_key` holding one viable reference design and the decisions
  it turns on. The counts it asks for come from the kind's
  `REQUIREMENT_COUNT`, `CONSTRAINT_COUNT` and `KEY_DECISION_COUNT`, the
  ranges the boundary holds, so the two cannot disagree.
- **Constraint count line.** `CONSTRAINT_COUNT_LINE`, in both modes,
  repeats the constraint count as a firm rule: write exactly 2 or 3, never
  more, and fold any further limit into a constraint or the scenario. A
  paid run still drew 4 constraints from the range alone. The numbers come
  from `CONSTRAINT_COUNT`; the "or" wording assumes a range of two values,
  which `system_design_spec` asserts. Requirements keep only the range,
  since 2 to 5 reads poorly as a list of exact counts and no run refused
  them for their count.
- **Length line.** `LENGTH_LINE`, in both modes, asks for each requirement
  and constraint within `SystemDesign.guided_steps.short_text_target` and
  for `reference_design` within `REFERENCE_DESIGN_TARGET`. The short target
  is read from the Guided settings because they already hold
  `MAX_SHORT_TEXT_LENGTH` minus `GuidedSteps::SHORT_TEXT_HEADROOM`, so the
  lists and the steps get one number. `REFERENCE_DESIGN_TARGET` is
  `PlantedKey::MAX_LENGTH` times `REFERENCE_DESIGN_SHARE` (0.8), so the
  prompt asks for 1200 while the boundary keeps 1500. A paid run that
  stated 1500 still drew drafts of 1616 and 1503 characters. A share fits
  better than a fixed headroom here: 40 characters is no margin on 1500.
  The retry lines name the boundary's limits, since they report why a
  draft was refused (see
  [Guided steps for more kinds](../../../../../decisions/system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033)).
- **Mode lines.** `MODE_GUIDANCE` holds one block per support mode. The
  Independent block forbids naming any part of the design the learner can
  see. The Guided block asks for steps that fit this exercise, choice steps
  with plausible weaker options, and a synthesis the steps do not already
  answer. A plan with no mode gets the Independent block, matching the
  Independent shape ingest then requires.
- **Schema.** The Guided schema adds `parts` and `synthesis`; the
  Independent schema leaves both out. The fake provider tells the two apart
  by `"synthesis":` in the prompt.
