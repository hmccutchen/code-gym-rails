# app/models/exercise_section/guided_steps/generation.rb

The generation prompt's lines for a Guided section in steps, and its
schema fields, filled in from a kind's `GuidedSteps::Config`.
`GuidedSteps::Kind#guided_generation_guidance` and `#guided_schema_fields`
call it; a kind adds them only to its Guided prompt, so its Independent
prompt does not change.

- **Counts from the config.** The step and option ranges come from
  `part_count` and `other_option_count`, the ranges the boundary holds, so
  the prompt and the check cannot disagree.
- **Length targets from the config.** One line states the lengths to
  write: `Config#short_text_target` for each step's prompt, each option and
  the synthesis, and, for a kind with choices, `key_text_length` for the
  hidden "why". The target sits below `short_text_length`, the bound
  `GuidedSteps.usable?` holds, so a draft that runs a little past the
  target still passes. The retry line
  (`GenerationPrompt::RetryReasons.guided_parts_unusable`) names the bound
  itself, since that is what the draft was refused for. The "why" keeps its
  stated bound, since no draft has run past it. The first slice C run refused
  all 20 Pattern drafts as `parts_unusable`, and the 4 Pattern drafts a
  $0.31 diagnostic inspected each had a synthesis of 316 to 386
  characters. The 4 Architecture refusals were not inspected; its step
  count follows its constraint count, so a count mismatch is as likely as
  length. The re-measure after the line was added refused one Pattern
  draft of 10, for a synthesis of 255 characters against the stated 240,
  which is why the line now asks for the lower target.
- **Schema indentation.** `.schema_fields` returns lines indented to sit
  inside a kind's schema fragment, with fields at 4 spaces, as
  `ExerciseSection.schema_fragment` requires.
- **Written-only kinds.** With `choices` false the guidance describes
  written steps alone and the schema leaves out the choice step.
- **A fixed step order.** For a kind whose config sets `step_order` (Code
  Review), the first line says the steps come in a fixed order in place of
  "chosen to fit this exercise", the synthesis line drops "must not add up
  to the full" task, since the roles cover the whole review by design, and
  a last line states each step in order ("Step 1 is a written step asking
  ..."), with the step count and numbers taken from the order. The schema
  example lists one entry per role in that order, so a written first step
  comes first. A kind without an order keeps its text byte for byte.
