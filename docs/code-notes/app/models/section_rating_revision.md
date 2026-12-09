# Post-review difficulty corrections

The learner owns a correction through the daily response. Saving holds the
owner lock before the response lock, so account deletion and competing
edits follow the same order. The posted revision ID represents the choice
the learner saw. Repeating the current choice adds no row. A different
choice from a stale form asks the learner to check the latest rating.
A return to the original rating is a new revision when it changes the
current choice.

The latest row for a section is ordered by correction time and then ID,
as specified by the schema. A write keeps the new timestamp at least as
late as the most recent one under the lock. The tie breaker keeps the new
row visible if two writes have the same clock value. The per-section
association loads one row per section even after repeated corrections.

See [Post-review self-rating revisions](../../../decisions/post-review-self-rating-revisions.md)
for eligibility and the planning and mastery boundaries.
