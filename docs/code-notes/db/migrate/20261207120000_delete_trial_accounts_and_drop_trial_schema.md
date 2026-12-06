# DeleteTrialAccountsAndDropTrialSchema

The second half of removing the free trial. PR #899 removed the trial code
and told `User` to ignore the trial columns; this migration removes the
trial data and the schema that held it. The owner decided to delete the
trial accounts and the house-key usage rows rather than keep them.

## Which accounts it deletes

A trial account is one with any trial column set (`invite_code_id`,
`trial_started_at`, `trial_ends_at` or `trial_consented_at`) and no key of
its own (`api_keys IS NULL`). `User#start_trial!` set all four columns
together. `InviteCode` nullified `invite_code_id` when a code was deleted, so
the check reads every column, not just one.

The key check follows the trial code's own `User#on_trial?`, which was
`trial? && !api_key_present?`: an account that started a trial and then
saved its own key stopped being a trial account and kept working on that
key. Those accounts stay, and lose only the trial columns. `api_keys` is
normalized to NULL when the map is empty (`normalizes :api_keys`), so
`IS NULL` is the SQL form of "holds no key". An anonymized trial account has
no keys and is deleted.

## Why it is SQL and not `AccountDeletion`

A migration runs again on every fresh database, long after the models
change. Calling `AccountDeletion` would tie this file to whatever
`AccountData::FATES` and the models say on the day it runs, and would load
`User` against a table whose trial columns it no longer knows. The SQL
follows the fate map as it stands at this commit, in the same order: rows
go before the rows their foreign keys point at, `suggested_concepts`
loses only `reviewed_by_id`, and `provider_model_catalogs` goes with the
user row through its cascading foreign key. Tables with a
`daily_exercise_id` are also cleared by the trial accounts' sets, so no
foreign key blocks the set's delete. The migration spec checks every table
`UserReferences` finds, so a table added to the fate map before this file
runs on a database is caught there.

Unfinished Solid Queue jobs that name a deleted account are left alone.
`UnfinishedJobs` matches them by reading each job's serialized arguments in
Ruby, which a self-contained migration cannot do safely. An account with no
key gets no scheduled generation, and a job that runs for a deleted account
finds no user or fails to deserialize, writing nothing.

## Locking

It sets a 5-second `lock_timeout`, then locks the trial accounts' rows
`FOR UPDATE` before deleting anything, the user-first order the app's own
locks use. A request that inserts a row for one of those accounts waits on
that lock, and fails on the foreign key once the account is gone, instead of
making the migration's final delete fail.

## Why `down` raises

The deleted rows cannot come back, and no code reads the dropped columns,
so a `down` that only restored empty columns would suggest an undo that does
not exist. `ClearProviderKeysAndPushSubscriptions` raises for the same
reason.

## The dropped index

`index_api_usages_on_provider_and_house_key_and_created_at` served
`TrialAllowance`'s count of house-key calls per provider. No query left
filters usage rows by provider and time across users: `own_key_totals`
filters by `user_id`, which has its own index. So no index replaces it.
