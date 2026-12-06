# app/services/practice_generation.rb

## Capture and commit

`.capture` freezes the owner's settings, date, and schedule context under
the user lock, including the active credential identity without its secret.
Active capture reads practice evidence for all offered kinds
through `KindPreferences.offered_to`, so eligible optional kinds can carry
their own requests and struggle evidence. Initial commit checks the captured
predecessor again. An existing set for the date wins a duplicate attempt.

Commit writes `section_order` with the content. For formats 2 and 3, the generated
keys must match the single selected key. Historical-format and inactive
results derive the manifest through the recorded layout. Replacement checks
the exercise claim and absence of an active addition under lock, then writes
content and manifest together. For a row with a schedule, the replacement's single-slot plan already carries the
original turn and service continuation. Replacement of a row without a
schedule leaves the schedule absent.

## Shared steps

`PracticeGeneration` and `PracticeGeneration::Addition` include
`PracticeGeneration::Shared` for context freezing, the captured-input
recheck (`#current?`) and `#record_judge_solves`. Its note is
`docs/code-notes/app/services/practice_generation/shared.md`.

## Appending one requested section

`.capture_addition` and `.commit_append` delegate to `PracticeGeneration::Addition`.
Append reuses captured settings, predecessor validation and judge-solve
recording through the shared module, while preserving earlier content, `generated_at` and draft scope.
Its claim, manifest, requested kind and bound credentials are rechecked
before the write. The existing scheduling predecessor is read for planning
and freshness; append never rewrites a different predecessor row. The target's
schedule-note behavior is documented in
`docs/code-notes/app/services/practice_generation/addition.md`.
