# app/models/exercise_section/system_design/generation.rb

The text System Design adds to the generation prompt, kept beside the kind
as PR Review's generation text is.

- **Shared lines.** A short scenario, functional requirements,
  constraints with real numbers or limits, one design objective, and a
  hidden `answer_key` holding one viable reference design and the decisions
  it turns on. The counts it asks for come from the kind's
  `REQUIREMENT_COUNT`, `CONSTRAINT_COUNT` and `KEY_DECISION_COUNT`, the
  ranges the boundary holds, so the two cannot disagree.
- **Length line.** `LENGTH_LINE`, in both modes, asks for each requirement
  and constraint within `SystemDesign.guided_steps.short_text_target` and
  for `reference_design` within `PlantedKey::MAX_LENGTH`. The short target
  is read from the Guided settings because they already hold
  `MAX_SHORT_TEXT_LENGTH` minus `GuidedSteps::SHORT_TEXT_HEADROOM`, so the
  lists and the steps get one number. The reference design gets the
  boundary's limit, as a step's `why` does. The retry lines name the
  boundary's limits (see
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
