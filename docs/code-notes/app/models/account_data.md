# `AccountData`

`FATES` is the one list of what deleting an account does to each table
that refers to a user (`docs/decisions/deleting-an-account.md`). Each entry
has a kind from `KINDS`, the columns through which the table refers to the
person, a one-line reason, and for `:delete` and `:nullify` a `rows` lambda
that returns the person's rows.

The hash order is the deletion order: a row goes before the row its
foreign key points at, so `review_follow_ups` comes before
`daily_responses`, the tables pointing at `daily_exercises` come
before it, and `users` is last.

`daily_recalls` precedes `daily_exercises` so the account deletion
transaction removes the recall history before deleting its sets.

`AccountDeletion` acts on the kinds; `spec/conventions/user_data_coverage_spec.rb`
reads `columns` and fails when the schema has a reference with no entry.
`:cascades` and `:keep` entries are there so the coverage spec and a reader
see that the table was considered; deletion does nothing for them.
The `provider_model_catalogs` foreign key cascades with the owner row.
Account deletion therefore needs no catalog model or query during the
schema-only release.

`invite_codes` is a `:keep` entry although no row of it names a person. It
is left from the removed free trial, with no model, and the only link to an
account is `users.invite_code_id`, which goes with the `users` row. The
entry stays until the follow-up migration drops the table, so a reader of
the list sees every table that once took part in deletion. It used to have
its own kind, `:give_back_seat`, which handed the account's seat back.

The file names every table that refers to a user, including the duck
thread and level suggestion tables, so the isolation specs that scan for
those names list it as one of the files allowed to name them. It
holds data only and reads no one's state.
