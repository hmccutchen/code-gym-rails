# DropTrialColumns

The last step of removing the free trial. It drops the users foreign key to
`invite_codes`, the `invite_codes` table, the four users trial columns
(`invite_code_id`, `trial_started_at`, `trial_ends_at`,
`trial_consented_at`) and `api_usages.house_key` with its index.

## Its deploy gate

It ships one release after `DeleteTrialAccountsAndHouseKeyUsage`, which
deleted the trial accounts and the house-key usage rows and added
`house_key` to `ApiUsage.ignored_columns`. `railway.toml` runs
`db:migrate` before the new release takes traffic, while the previous web
and worker still run. That previous release ignores every column dropped
here, so dropping them under it breaks nothing
(`.claude/rules/deployment.md`, Migrations). Code that still reads
`house_key` would lose the Account page and every usage row write until
the new release took over.

## The lock timeout

Each drop takes an exclusive lock on `users` or `api_usages`, held until
the migration's transaction commits, while the previous release is still
serving. `SET LOCAL lock_timeout` makes the migration give up after
`LOCK_TIMEOUT` when a live transaction holds either table, instead of
queuing every request behind it. A timeout rolls back the whole drop and
fails the deploy, which can then be retried.
`DeleteTrialAccountsAndHouseKeyUsage` sets the same timeout.

## The dropped index

`index_api_usages_on_provider_and_house_key_and_created_at` served the
removed `TrialAllowance`'s count of house-key calls per provider. No query
left filters usage rows by provider and time across users:
`ApiUsage.own_key_totals` filters by `user_id`, which has its own index. So
no index replaces it.

## Why `down` raises

The previous release ignores these columns, so a rollback to it needs
nothing back. Restoring empty columns would suggest the trial data could
return, which `DeleteTrialAccountsAndHouseKeyUsage` already ruled out.
