# app/services/practice_generation/reminders.rb

The only part of generation that touches `LearnerItem`. Both methods run
under the user row lock `PracticeGeneration` already holds.

## `.capture`

Copies each open, unexpired item into a plain hash, and the context freezes
it. The provider call then works from what was open when it started. The date
is the set's own, so a reminder in its last day still counts.

## `.close_used!`

Closes the used items that are still open and returns the note for the row.
An item dismissed, expired or deleted during the call is skipped, and the
`used` counts say what was closed, not what the model claimed. An empty hash
means nothing was offered, so the row gets no key.
