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

A newly captured automatic exercise can use the learner's training focus
as scenario guidance. The focus is a snapshot. A later preference edit
does not invalidate work already captured. See
[Optional training focus](../../../decisions/training-focus.md).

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

## Accepted review findings

An automatic starter captures eligible findings and their acceptance times under
the user lock. Add and Start over bypass this input. Provider calls run after
capture. A later acceptance waits for another starter. The planner can spend
one owed retention or drill opportunity before a target. Capture reads the newest
maintenance or target marker for each exact acceptance in one query, ordered by
work date and exercise ID. A second query returns only the acceptance IDs with
submitted, matching normal-retry evidence. Both reads use the locked owner.
Each committed target
starts a new wait if the learner still has the finding scheduled.

Initial commit compares the exact judged target with the final section and
planned assignment. It writes the target and acceptance together in private
plan notes when the same learner still has that acceptance and source evidence.
If the learner cancelled or the source changed, the judged exercise can still
be saved as ordinary practice. A mismatched judged artifact is discarded.
Replacing the exercise removes its delivery and maintenance markers. Appending
a different exercise preserves the initial section and its markers.

## Open learner reminders

A new automatic set captures the engineer's open reminders with the rest of
the context, through `PracticeGeneration::Reminders`. Add and a replacement
capture none. `#commit_new` closes the ones the judged set used just before
it writes the row, in the same transaction, so a set that is superseded,
duplicated or fails to save closes nothing. See
`docs/code-notes/app/services/practice_generation/reminders.md`.
