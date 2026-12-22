# app/services/practice_generation/reminders.rb

The only part of generation that touches `LearnerItem`. Both methods run
under the user row lock `PracticeGeneration` already holds.

## `.capture`

Copies each open, unexpired item into a plain hash, and the context freezes
it. The provider call then works from what was open when it started. The date
is the set's own, so a reminder in its last day still counts.

Each hash also says whether the item's concept is resting in its bucket
(`paused`), read under the same lock from `PracticeGeneration.paused_concepts`,
which accepted findings read too. The fact sits on the reminder, so
`ExerciseDraft` keeps it from `DailyPlan` along with the rest. The query runs
only when a reminder is open.

## `.close_used!`

Closes the used items that are still open and returns the note for the row.
An item dismissed, expired or deleted during the call is skipped, and the
`used` counts say what was closed, not what the model claimed. An empty hash
means nothing was offered, so the row gets no key.
