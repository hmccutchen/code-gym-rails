# app/models/exercise_section/system_design/generation.rb

The text System Design adds to the generation prompt, kept beside the kind
as PR Review's generation text is.

- **Shared lines.** A short scenario, functional requirements,
  constraints with real numbers or limits, one design objective, and a
  hidden `answer_key` holding one viable reference design and the decisions
  it turns on. The counts it asks for come from the kind's
  `REQUIREMENT_COUNT`, `CONSTRAINT_COUNT` and `KEY_DECISION_COUNT`, the
  ranges the boundary holds, so the two cannot disagree.
- **Mode lines.** `MODE_GUIDANCE` holds one block per support mode. The
  Independent block forbids naming any part of the design the learner can
  see. The Guided block asks for steps that fit this exercise, choice steps
  with plausible weaker options, and a synthesis the steps do not already
  answer. A plan with no mode gets the Independent block, matching the
  Independent shape ingest then requires.
- **Schema.** The Guided schema adds `parts` and `synthesis`; the
  Independent schema leaves both out. The fake provider tells the two apart
  by `"synthesis":` in the prompt.
