# app/models/exercise_section/system_design/parts.rb

System Design's settings for a Guided section, which
`ExerciseSection::GuidedSteps` reads (`CONFIG`, returned by
`SystemDesign.guided_steps`): 3 to 5 steps (`PART_COUNT`), 1 or 2 weaker
options on a choice step (`OTHER_OPTION_COUNT`), steps that may be choices,
the 240-character short text bound the kind uses for its lists, and the
wording the shared prompt lines fill in ("design", "the stated
requirements", "a stated requirement or constraint").

The machinery itself (the boundary check, the option roll, the reader, the
answer in words, the duck's context and the review lines) moved to
`GuidedSteps` in CG-03.3.1, so other kinds can use it. This module keeps
the constants specs and stored sections already name (`FIELD`,
`SYNTHESIS_ID`, `KEY_FIELD`, `OPTION_IDS`, `MAX_WRITTEN_LENGTH`) and
`.read`, which hands on to `GuidedSteps.read`. The stored shape is
unchanged.
