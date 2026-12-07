# DeleteTrialAccountsAndHouseKeyUsage

The second step of removing the free trial. PR #899 removed the trial code
and told `User` to ignore the trial columns. This migration deletes the
trial data: the trial accounts and the usage rows the shared house key paid
for. The owner decided to delete both rather than keep them.

It drops nothing. `railway.toml` runs `db:migrate` before the new release
takes traffic, while the old web and worker still run, and the old
`ApiUsage` reads `house_key` and writes it on every insert. So this release
adds `house_key` to `ApiUsage.ignored_columns`, and the next release
(`DropTrialColumns`) drops the trial columns, `invite_codes` and `api_usages.house_key`, following the
rule in `.claude/rules/deployment.md` that a column is ignored for one
release before it is dropped.

## Which accounts it deletes

A trial account here is one where all three hold:

- a trial column is set (`invite_code_id`, `trial_started_at`,
  `trial_ends_at` or `trial_consented_at`). `User#start_trial!` set all four
  together, but deleting an invite code nullified `invite_code_id` and left
  the dates, so the check reads every column;
- `api_keys` is NULL, which is how an account with no key is stored
  (`normalizes :api_keys` turns an empty map into NULL);
- no usage row of the account has `house_key = false`.

The trial code's own `User#on_trial?` was `trial? && !api_key_present?`: an
account that started a trial and then saved its own key stopped being a
trial account. The key check alone misses some of those, because
`ClearProviderKeysAndPushSubscriptions` (2026-10-21) cleared every stored
key. An account that converted before then and never entered its key again
looks like a trial that never converted. A usage row its own key paid for
survives that clearing and proves the conversion, so such an account stays.
The kept accounts lose only the trial columns, in the next release.

The set of accounts is read once, into a temporary table, before any row is
deleted and before the house-key rows go, so the later deletes cannot
change who counts.

An anonymized trial account has no keys and no own-key rows, so it is
deleted with the others rather than left for the separate run that cleans
up anonymized accounts (`docs/decisions/deleting-an-account.md`).

## Why it is SQL and not `AccountDeletion`

A migration runs again on every fresh database, long after the models
change. Calling `AccountDeletion` would tie this file to whatever
`AccountData::FATES` and the models say on the day it runs. The SQL follows
the fate map as it stands at this commit, in the same order: rows go before
the rows their foreign keys point at, `suggested_concepts` loses only
`reviewed_by_id`, and `provider_model_catalogs` goes with the user row
through its cascading foreign key. Tables with a `daily_exercise_id` are
also cleared through the trial accounts' sets, so no foreign key blocks the
delete of a set. `invite_codes` is kept, as the fate map says, until the
next release drops it. The migration spec checks every table
`UserReferences` finds, and checks that the tables it deletes from are
exactly the ones the fate map marks `delete`.

Unfinished Solid Queue jobs that name a deleted account are left alone.
`UnfinishedJobs` matches them by reading each job's serialized arguments in
Ruby, which a self-contained migration should not do. An account with no
key gets no scheduled generation, and each job that takes a user id looks
the user up and stops when it finds none.

## Locking

It sets a 5-second `lock_timeout`, then reads the trial accounts into the
temporary table and locks their rows `FOR UPDATE` in the same statement,
before deleting anything, in the user-first order the app's own locks use.
A request that inserts a row for one of those accounts waits on that lock
and then fails on the foreign key, instead of making the migration's final
delete fail.

The read and the lock are one statement on purpose. Under PostgreSQL's
default isolation (READ COMMITTED) each statement sees the data as it is
when that statement starts. With a separate locking `SELECT` followed by a
second read into the table, an account whose key was removed between the
two would match only the second read and enter the table without a lock.
The migration spec checks that exactly one statement evaluates the trial
condition and that it locks.

## Why `down` raises

The deleted rows cannot come back. `ClearProviderKeysAndPushSubscriptions`
raises for the same reason.
