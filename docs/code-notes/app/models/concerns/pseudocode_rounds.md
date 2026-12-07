# app/models/concerns/pseudocode_rounds.rb

`PseudocodeRounds` holds `DailyResponse`'s pseudocode-round group: the readers, the merge, and the claim, record and release of a critique. It moved out of `DailyResponse` to keep that class under its length limit; callers still reach every method through `DailyResponse`.

## `#merge_pseudocode_round!`

Nil values are dropped from the merged round. That lets a caller clear a claim in the same merge that records its result.

## `#pseudocode_critique_claimed?`

It reuses `REVIEW_CLAIM_STALE_AFTER` on purpose: both checks ask whether a paid provider call may still be running.

## `#claim_pseudocode_critique!`

Claims the round before the provider call, so the once-per-section cap on a
paid call also bounds the spend. It returns `[token, nil]`, or `[nil,
refusal]`: `:stale` when the exercise's draft scope no longer matches the
page's or the response is gone, `:already_checked` when the round is
critiqued and `:check_running` while a fresh claim is in flight. The last two
name the locale keys the controller shows. It takes the locks through
`DailyExercise#with_response_locked` (user, exercise, response), so the
scope is read from the locked exercise row and a regeneration or start over
cannot land between the check and the claim.

This claim doesn't use `Claimable`, because it is a key inside the
`pseudocode_rounds` JSON column, one per section, and `Claimable` takes a
claim with one conditional `UPDATE` on a column. It keeps the same rules
under the row lock instead: the token is the timestamp written, at
microsecond precision, and only the caller holding it may write or release.

## `#record_pseudocode_critique!` and `#release_pseudocode_critique!`

Both check the token under the row lock first. A call that outran the stale
window may find its claim taken over. Writing or clearing then would wipe the
newer call's claim and let a third paid call start while the second is still
running. Recording the result also releases the claim, so the two can never
disagree. A release after a handled provider failure hands the round back, so
the engineer can retry without waiting out the stale window.
