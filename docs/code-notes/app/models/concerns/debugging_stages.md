# app/models/concerns/debugging_stages.rb

`DebuggingStages` reads `daily_responses.debugging_stages`, where a Debugging
section's stage answers are frozen before the next stage's evidence is
shown. It copies `PseudocodeRounds`: per-section state in its own jsonb
column, keyed by section.

Each section holds a list of `{ "answer", "frozen_at" }` entries in stage
order. The reader stops at the first entry it cannot read, so a later stage
never counts while an earlier one is missing. A malformed value reads as no
stages, and so does a process whose loaded schema has no column yet.

CG-01.11 ships only the reader. CG-01.13 adds the writer under
`DailyExercise#with_response_locked`.
