# app/models/duck_thread.rb

The decision behind this model is `docs/decisions/the-duck-thread-is-stored.md`.

## `.for`

Returns the day's row, or an unsaved one when there is none, so a read never
writes. The dashboard reads through `DailyExercise#duck_thread`, which caches
the row across the sections it renders.

## `.append!`

Called after the provider replies, never around it, so no lock is held during
the call. Through `.under_locks` it takes the owner's user row (`FOR SHARE`),
then `DailyExercise#with_response_locked`, then the row lock: the order
`User#carry_forward` already uses. The user lock is there because
`AccountDeletion` deletes threads under its own lock on that row; holding it
means a reply that lands after the account was deleted finds no owner (or,
for an account anonymized before real deletion, an anonymized one) and
writes nothing, instead of recreating the row. Under them it refuses the reply when the day was submitted, when the set
was regenerated (the committed scope differs from the one the turn was read
under), or when the section's version moved. The caller passes the version of
the thread it sent the provider, not the page's number, so a stored reply
always continues the history the duck actually saw.

## Outcomes

`.append!` and `.clear!` return the new version, or a symbol naming what moved
while they waited: `:deleted`, `:submitted` or `:stale`. `.under_locks` checks
the account, the submitted state and the set; `.append!` adds the version.
The controller maps them to messages, so the model never picks wording.
`.stored?` is the one statement that an outcome means the write landed (the
new version, an Integer). The controller asks it before writing the trial
log lines and in `#duck_outcome`, so neither spells the rule out again.

## `.clear!`

Re-checks the set under the lock, as `.append!` does: a regeneration that
commits after the controller's check would otherwise let an old page's Clear
reset the new set's thread. It always moves the version, so a reply on its way is refused even when the
section held nothing yet, which is the usual state while a first reply is
slow. It creates the row if there is none for the same reason. It counts a
clear only when there were turns to clear.

## `.start_over!`

Empties every section and moves its version instead of deleting the row.
Deleting it restarted versions at 0 under the same set, so a second tab still
showing version 2 could line up with a rebuilt thread's version 2. It writes
nothing when there is no row.

## `.under_locks`

`FOR SHARE` rather than `FOR UPDATE`, so two duck writes for one user don't
queue behind each other, while `AccountDeletion`'s `FOR UPDATE` still waits for both.

## `.row_for`

Creates the row on the first write. Both writers hold the exercise lock, so
two first writes don't race; the unique index and the rescue are there for
any writer that doesn't, and the loser reads the winner's row, as
`ResponsesController#persisted_response_for` does.

## `.write`

`with_lock` reloads the row, so the scope check and the version check read
what is committed. A row stamped with another draft scope belongs to a set
that has since been regenerated, and starts over empty.

## `#turns_for`

Builds each turn from `role` and `content` only. The page's turns value, the
switch-off duck history and `ExtractLearnerItemsJob`'s turns all come from
here, so anything else stored in an entry or a turn, such as `cleared` or an
assistant turn's `point`, can't reach any of them.

## `#turns_for_duck`

The duck's own history under `DUCK_NARROWING`, and read only by `DuckAnswer`
with the switch on. It is `#turns_for` with each assistant turn's stored
`point` written back as a last `Point: <label>` line
(`DuckReply.with_point`), so the duck sees the labels it gave and can keep a
point's wording. Only assistant turns get one, and only the server's stored
point, so a label in a user message or posted data never comes back. User
turns are still wrapped by `UserText.tag_history` in `DuckPrompt.generate`.
The owner accepted that the duck may lean on a label it has already given.

## `.append!`'s `point:`

Stored on the assistant turn only, and left out when nil, so a thread written
with `DUCK_NARROWING` off is byte for byte what it was. A label typed in a
user message is just content: nothing parses it.

## `#narrowing_due?`

The duck narrowing gate. It reads the last two stored assistant turns and
opens only when both end in `?` and share a present point. It compares with
`uniq.size == 1`, because `uniq.one?` counts truthy values and would read
`["the loop", nil]` as one label. A dropped label on either turn shuts it,
and Clear and Start over empty the turns, so they shut it too.

## `#last_point`

The newest assistant turn's point, for the `[duck_point]` log's `matched=`.

## `#user_turn_count` and `#cleared_count`

`DailyExercise#duck_use_by_section` reads these two to snapshot Duck use at
submit. The turn count is a lower bound on the questions asked, since a Clear
removes turns, and the clear count adds only the clears that emptied turns
(`.clear!`). The finding result therefore carries no number
(`docs/decisions/targeted-teaching.md`).
