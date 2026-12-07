# DropLearningTrackFromUsers

Drops `users.learning_track`. `User` listed it in `ignored_columns` for well
over one release and nothing reads or writes it
(`docs/decisions/tracks.md`), so the migration can ship in the same change
that removes the `ignored_columns` line (`.claude/rules/deployment.md`,
Migrations). The previous web and worker still run during `db:migrate` and
ignore the column.

It sets a `SET LOCAL lock_timeout`, as `DropTrialColumns` does, so a live
transaction holding `users` fails the deploy instead of queuing requests.

`down` raises: the release before this one ignores the column and nothing
needs it back.
