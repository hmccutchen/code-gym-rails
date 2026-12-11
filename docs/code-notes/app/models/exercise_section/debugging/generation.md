# app/models/exercise_section/debugging/generation.rb

`ExerciseSection::Debugging::Generation` holds the Debugging generation
text and schema fragment, as `SystemDesign::Generation` does for its kind.
The counts in the text come from the constants on `Debugging` and
`Debugging::Stages`, so the prompt and the boundary cannot disagree.

Stage 1 must not name or point at the cause, and at least two causes must
fit the symptom alone; the judge checks both.

A Guided case gets the Independent text unchanged plus one line asking for a
hint per stage, and the schema gains a `hint` field at the top level and in
each stage. Every addition is empty for Independent, so its prompt stays
byte for byte the same (`generation_user__debugging__independent`).
