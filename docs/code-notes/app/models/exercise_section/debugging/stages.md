# app/models/exercise_section/debugging/stages.rb

`ExerciseSection::Debugging::Stages` turns a stored case into its stages.
Stage 1 is the public question with the symptom as its evidence. Later
stages come from `answer_key.stages`, read while each entry has both a
prompt and evidence, so a malformed stored stage (such as the CG-01.11
fixture's, which has no prompt) is never revealed.

`.visible` is the one projection: it starts from
`ExerciseSection.section_without_answer_keys`, so nothing hidden survives,
and adds `revealed_stages` for stages 2 through `through`. Every
pre-submission reader goes through it.

`.open_stage` clamps the frozen count to the last stage, so a submitted
response whose every stage is frozen still names a real stage.
