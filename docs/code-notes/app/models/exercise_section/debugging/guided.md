# app/models/exercise_section/debugging/guided.rb

`ExerciseSection::Debugging::Guided` holds what the Guided format adds to a
Debugging case (CG-01.14). The case itself is the same as an Independent
one.

- **Fixed questions per stage role.** Stage 1 is `first`, the last stage is
  `last` and a stage between them is `middle`, so a two-stage case goes
  straight from `first` to `last`. The text lives in the locale
  (`sections.debugging.guided.sub_prompts`), since the server owns it and the
  page shows it. The open stage's questions become its answer scaffold.
- **One hint per stage.** Bounded at `MAX_HINT_LENGTH` (240), and required
  for every stage of a Guided case. `.arrange_stage_one_hint!` and
  `.stage_hint` keep and trim them for Guided and drop them otherwise.

It reads the mode from the section's `support_mode` stamp, or from the
`support_mode:` ingest passes before the stamp is written.
