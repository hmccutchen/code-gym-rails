# app/models/exercise_section/guided_steps/generation.rb

The generation prompt's lines for a Guided section in steps, and its
schema fields, filled in from a kind's `GuidedSteps::Config`.
`GuidedSteps::Kind#guided_generation_guidance` and `#guided_schema_fields`
call it; a kind adds them only to its Guided prompt, so its Independent
prompt does not change.

- **Counts from the config.** The step and option ranges come from
  `part_count` and `other_option_count`, the ranges the boundary holds, so
  the prompt and the check cannot disagree.
- **Schema indentation.** `.schema_fields` returns lines indented to sit
  inside a kind's schema fragment, with fields at 4 spaces, as
  `ExerciseSection.schema_fragment` requires.
- **Written-only kinds.** With `choices` false the guidance describes
  written steps alone and the schema leaves out the choice step.
