---
paths:
  - "railway.toml"
  - "railway.worker.toml"
  - "Dockerfile"
  - "config/database.yml"
  - "config/queue.yml"
  - "config/recurring.yml"
  - "config/puma.rb"
  - "config/environments/**"
  - "config/initializers/active_record_encryption.rb"
  - "lib/boot/**"
  - "app/clients/schema_wait.rb"
  - "db/migrate/**"
---

# Railway deployment


- Project: `Code Gym` (ID: `5b53ac62-bdb2-4e8d-a7f2-7a457b06ba4e`)
- Production deploys wait for CI on `main`. Railway deploys web and worker only after the GitHub Actions run on the merge commit passes, and skips both when it fails (commit status `Skipped - CI check suite failed`). The next commit on `main` that passes deploys everything merged since. After a merge, read the `Code Gym - web` and `Code Gym - worker` statuses on the merge commit before treating a release as deployed, or before merging a release that depends on it.
- Web service: `web-production-246e40.up.railway.app`
- Services: web, worker, Database (Railway's Postgres 18 template, which replaced a plain `postgres:16` service after the October 2026 breach)
- Web start command: `bundle exec puma -C config/puma.rb` (set in `railway.toml`; don't use `rails server -p $PORT` — Railway start commands run in exec form, so `$PORT` is never shell-expanded, while puma reads `PORT` from ENV)
- Worker start command: `bundle exec rake solid_queue:start` (set in `railway.worker.toml`; the worker service's Settings → Config-as-code file path must point at `/railway.worker.toml`, otherwise it inherits the web config and fails healthchecks)
- Worker pre-deploy: `bundle exec rails db:wait_for_schema` (`SchemaWait`). Railway starts web and worker concurrently and orders neither, so on a PR app — where the database starts empty — a worker that wins the race dies on boot reading `solid_queue_recurring_tasks`. It waits rather than migrating: migrations keep one owner (the web pre-deploy), because `db:migrate` against an empty database performs an *unlocked schema load*, so a second migrator races and the loser dies on a duplicate constraint
- Queues and workers: a job that calls an AI provider runs on `provider_calls` (`GenerateDailyExercisesJob`, `RegenerateExerciseJob`, `GenerateConceptReferenceJob`, `GenerateRecognitionGuideJob`, `ExtractLearnerItemsJob` and `PrepareDailyRecallJob` at `JobPriority::BACKGROUND`); everything else runs on `default` (`SendPushReminderJob`, `SweepDuckThreadsJob`, `SweepLearnerNotesJob`, mailers, and `EnqueueDueGenerationsJob`, the hourly hand-out, which only enqueues). `JobPriority` holds the three priorities; Solid Queue takes lower numbers first within a queue, and breaks a tie by job id. A job a person waits on (a generation started from the dashboard, a single Learn write-up) runs at `JobPriority::CLICK`, the default 0, and the hand-out gives each job it starts `JobPriority::SCHEDULED`, so a click runs ahead of the scheduled sets. Learn's bulk presses (`LearnController#prepare` and `#prepare_ladders`) and the concept write-ups a saved set queues (`GenerateConceptReferenceJob.queue_missing` from `GenerateDailyExercisesJob` and `RegenerateExerciseJob`) run at `JobPriority::BACKGROUND`, below the scheduled sets, so a set enqueued after them still runs first, whether from a later hour or later in the same hand-out (`docs/decisions/learn-content-per-user.md`, L3b). A click for a concept a press already queued gets its own job: `GenerateConceptReferenceJob`'s permit key starts with the priority, and the claim the job takes when it runs (`AdvisoryLock`) keeps the two to one provider call. That claim is a PostgreSQL session advisory lock, so the app needs a direct database connection: a pooler in transaction mode (PgBouncer) could split its lock and unlock across server sessions (`docs/code-notes/app/clients/advisory_lock.md`). `config/queue.yml` gives each queue a worker entry of its own, 3 threads for `provider_calls` and 2 for `default`, and each entry is a separate process, so a login email or a push reminder never waits behind minutes-long generations. No worker lists `"*"` or both queues, since either would let provider jobs take the general threads again. A new job names one of the two queues, and `spec/conventions/job_queues_spec.rb` fails on a provider job off `provider_calls`, a queue no worker serves, or a worker that takes both
- Database pool: `config/database.yml` takes its size from `DatabasePool.size` (`lib/boot/database_pool.rb`), the larger of `RAILS_MAX_THREADS` (default 5) and what one Solid Queue worker process can need while judging: a connection per thread of the largest worker entry in `config/queue.yml` (the provider worker's 3), one more per section for each of those threads' judge fan-out (`DatabasePool::SECTIONS_PER_DAY`, restated because `database.yml` is read before `app/` loads, and held equal to `ExerciseSection::MAX_SECTIONS` by a spec), and two for Solid Queue's polling and heartbeat — 17 today. Nothing needs setting on Railway, and `spec/lib/database_pool_spec.rb` fails if the pool falls below that sum. Connections open only when a thread asks for one, so the web service, which reads the same file, opens none of the extra ceiling unless it uses them. The sizing is so the fan-out never waits for a connection: each judge and retry thread checks one out only to write its `ApiUsage` row, and a pool too small for them would make that write wait out the checkout timeout. `GenerateConceptReferenceJob` holds its thread's one connection through its provider call, for its advisory lock, which the per-thread count already covers
- Retention the privacy page states: server logs are kept 7 days on the current plan (`PrivacyNotice::LOG_DAYS`), so changing that Railway setting means changing the constant in the same change. The page states no backups, since Railway database backups are off; turning them on means adding a line to the page about how long they keep a copy in the same change
- `LEARNER_NOTES` turns on learner notes (`docs/decisions/learner-notes.md`). It is read on both services: web shows the setting and the explain question and queues extraction, and the worker runs `ExtractLearnerItemsJob`, which makes no call with it off. It is off unless exactly `"1"`, and setting or unsetting it on web and worker is the owner's call, asked each time
- `DYNAMIC_RECALL` turns on generated recall questions
  (`docs/decisions/daily-recall.md`, "Generated questions"). It is read on
  both services: the worker queues and runs `PrepareDailyRecallJob` only with
  it on, and web shows the privacy page's generated-recall paragraph. It is
  off unless exactly `"1"`. Set it on web and worker only after both run the
  writer release, and setting or unsetting it is the owner's call. To roll back below that release, unset it and let queued
  `PrepareDailyRecallJob` rows drain first.
- Env vars already set in Railway: `RAILS_ENV`, `RAILS_MASTER_KEY`, all three `ACTIVE_RECORD_ENCRYPTION_*` keys, `DATABASE_URL` (points at the `Database` service)

## Migrations

- Daily recall adds the `daily_recalls` table. The web pre-deploy migration
  creates it before new web traffic can offer or complete recall, or delete
  an account using the new fate map. Worker jobs have no recall table
  dependency and may start independently. After an offer exists, preserve
  the table and account deletion coverage in a web rollback. See the
  [daily recall decision](../../docs/decisions/daily-recall.md#deployment).

- Daily practice ships its manifest and addition table with compatible readers before any feature writer emits those records. The reader artifact cannot generate or regenerate from new-format continuations. Before any new writer starts, stop manual and cron admission, stop or drain every legacy writer (including reader-stage web/worker, replicas, one-offs and in-flight provider calls), and verify none can resume. Verify migrations and loaded schema metadata, and deploy the functional artifact to both services before resuming admission. No mixed legacy/new writer window is allowed. After the first new-format note, fix forward or use a compatible functional rollback; never return to reader-only code or reset notes. See `docs/decisions/daily-practice-compatibility.md` for the preparation, test and cutover gates.

- Protected practice has its own P-S/P-C/P-A gates. P-S #741 supplies the
  request column. P-C implements compatible writers with initiation false;
  no new migration. Before P-A, verify web/worker SUCCESS at P-C or compatible
  descendants and stop every older writer. After v2 data exists, P-C is the
  rollback floor even after compaction. Never delete state to disable it.
  Keep #712/#714/#716 open through activation. See
  `docs/decisions/protected-practice-opportunities.md`.

- Mastery reconciliation ships S (columns), C (complete compatible writers,
  initiation false), then separately gated A (initiation true). Before A,
  positively verify web and worker SUCCESS at C or descendants and remove
  every pre-C writer, including replicas/one-offs. Existing receipts/suffixes
  always select reconciliation under the user lock, even with initiation off.
  Rollback A → C is supported; rollback earlier or deleting receipts is not.
  Keep #726 open through verified A deployment. The exact gates and costs
  are in `docs/decisions/daily-mastery-reconciliation.md`.

- The worker's pre-deploy waits for a schema, not for pending migrations, so
  a new column ships a release before any code reads it, and a column being
  removed is ignored by the model for one release before a migration drops
  it (`docs/decisions/tracks.md`, `docs/decisions/per-user-api-keys.md`).
- Learn content per user ships L1 to L5 with deploy gates
  (`docs/decisions/learn-content-per-user.md`). L1's migration can be
  reverted only until L2 ships: its `down` refuses once any
  `concept_references` or `recognition_guides` row has a `user_id`, and
  after that the rollback floor is L2's code. L4's copy
  (`CopySharedLearnContent`) has a deploy gate, stated in step 5 of that
  doc. The schema step after L5 (`RequireUserOnLearnContent`: delete
  shared rows, drop the partial indexes, make `user_id` NOT NULL) waits
  until L5 runs on web and worker, as step 6 states. Its `down` restores
  the schema but not the deleted rows, so after it runs the rollback floor
  is L5's code.
- `CreateLearnerNotes` adds `learner_notes`, `learner_items` and
  `users.learner_notes_enabled` a release before any code reads them, with
  their `AccountData::FATES` entries. Once a later release writes rows,
  that commit is the rollback floor: older code's `AccountDeletion` does not
  delete the new tables, so their foreign keys would stop an account
  deletion.
- Dynamic recall ships the additive columns and compatibility reader first.
  Web pre-deploy applies the migration. The compatibility release adds
  no worker reads or writes of the new columns. Verify compatible web and
  worker processes before activating the dynamic writer. Keep the reader
  and schema on any activation rollback. See
  `docs/decisions/daily-recall.md`.
- Multi-provider model routing ships its schema one release before the
  resolver depends on it. Verify the web pre-deploy migration and schema
  availability before deploying the resolver. Keep the schema once any
  reserved data is written. Install compatible web and worker route readers
  before exposing preference writes. See
  `docs/decisions/multi-provider-model-routing.md`.
- `AddSectionAidsToDailyResponses` (CG-03.1) added the
  `daily_responses.section_aids` column a release before any code read
  or wrote it. That gate has passed: the migration ran before CG-03.2, which
  records help used on a section, shipped to web and worker. The migration's
  `down` refuses once any row holds an aid, a draft included, and a submit
  with no help stores `{"sections":{},"recorded":true}`. The rollback floor
  is therefore the first saved aid or the first submit after CG-03.2
  deploys, whichever comes first. Code can still roll back to CG-03.1, which
  ignores the column (`docs/decisions/targeted-teaching.md`).
- Never rename a migration that has been pushed: the PR app has already run
  it under its old version (see "The preview migration version is
  reconciled" in `docs/decisions/tracks.md`).

## What Still Needs Work
1. ~~Email (login code emails won't work yet)~~ — production delivers via Resend's HTTP API (`delivery_method = :resend`; Railway blocks SMTP below Pro). Needs `RESEND_API_KEY`, `MAIL_FROM`, `APP_HOST` on both Railway services: see `docs/deploy/railway-smtp-setup.md`. Sending to teammates requires a verified domain in Resend.
2. ~~`config/environments/production.rb`~~ — done. Resend delivery, `default_url_options`, and `raise_delivery_errors` are wired up from `ENV`.
3. ~~`db:migrate` on Railway~~ — done. `railway.toml` now runs `bundle exec rails db:migrate` via `preDeployCommand` on every deploy, before the new version takes traffic.
4. **Seed a first user**: After deploy, run `rails console` on Railway and create the first user manually, then invite teammates.
5. ~~Remove `/test_login` after buying a domain~~ — done. The route, `SessionsController#test_login`, and ~~`spec/requests/test_login_spec.rb`~~ have been deleted; the `TEST_LOGIN_SECRET` env var can be unset on Railway if still present.

Apply the finding-practice table migration before loading the compatible account
deletion path. Verify the table and PR 1 readers on web and worker before
deploying scheduled finding writers. After learner choices exist, keep the
table and a rollback version that includes finding-aware account deletion.
See [Finding-specific practice](../../docs/decisions/finding-specific-practice.md).

The web pre-deploy migration creates `finding_practice_attempts` before web traffic can read or write immediate attempts. Its foreign key cascades on finding deletion. Keep the table when rolling back application code after the first attempt. The daily workers have no attempt-table dependency.

Deploy the nullable `exercise_additions.requested_variant` column before
deploying code that reads it. Before accepting named Add requests, replace
workers that only read the kind. To restore those workers, first stop named
requests and drain active named requests with compatible workers. Retain the
column and saved choices. Add now accepts Bug Hunt requests, so before
deploying it verify the widened constraint from #936 and replace workers
that understand only the earlier choices. See [Named variants](../../docs/decisions/on-demand-exercise-additions.md#named-variants).

Confirm the `section_rating_revisions` migration from #931 is applied before
deploying the correction controls and revision-aware planning readers.
Older web and worker versions tolerate the stored rows and use submitted
ratings until upgraded. Keep the revision table on application rollback.

Before merging the review-objection writer, the owner holds automatic
production deployments on both Railway services and confirms the #933
migration has completed. Close web admission, drain or stop in-flight
work, and verify all older web and worker replicas and generation one-offs
have retired. Start worker, then web, at the reviewed SHA. Verify both
services and every replica before admitting traffic. If the rollout cannot
enforce this order, ship readers only, verify retirement, then release
the writer separately. After the first objection retain the table. Roll
back to compatible readers or keep admission and generation paused until
those readers are restored.
See [Review objections](../../docs/decisions/review-objections.md#rollout).

Apply the `users.training_focus_revision` migration and verify the web
process's loaded schema before serving the new Setup form or accepting
focus writes. Preserve the stored counts on rollback and when restoring
the writer. Generation workers do not need the revision to draft.
A new training focus in Setup is readable by older generators, which can
also send it on a protected draft. Before exposing the writer, retire
older web, worker and one-off generators. Use the coordinated cutover or
generator-first release in [Training focus](../../docs/decisions/training-focus.md#release-order).
Retain saved choices and compatible generation behavior on rollback.

Choosing the Code Review type ships its two migrations with the code that
writes them (`AddSectionKindVariantsToUsers`,
`AllowCodeReviewTypesOnExerciseAdditions`). Only web writes either: Setup
saves `users.section_kind_variants` and Add stores a type key, both after
the web pre-deploy has migrated. A worker that loaded its columns before
the migration reads no standing type, so it plans Automatic
(`SectionKindSettings.for` and `PracticeGeneration::SETTINGS` tolerate the
missing column), and an older worker fails a request that names a new type
instead of planning it as an ordinary Code Review. Both rollbacks refuse
once a learner has saved or requested a type; keep the column and the
widened check after that. See
[Choosing the type](../../docs/decisions/code-review-content-modes.md#choosing-the-type-2026-12-10).

Guided Code Review's slice B (CG-03.4) ships `AddSectionKindSupportModesToUsers`
with its readers and no Setup control; slice D adds the control and offers
the mode with no migration. Rolling slice D back to slice C leaves stored
Guided sections readable and ignores a saved mode; see "Deployment (slice D)"
in the decision doc. A worker that loaded its columns before the migration reads no
standing mode (`SectionKindSettings.for` and `PracticeGeneration::SETTINGS`
tolerate the missing column). The `down` migration refuses once a learner
has saved a mode. See
[Guided Code Review](../../docs/decisions/system-design-and-debugging.md#guided-code-review-cg-034).

The System Design and Debugging foundation (CG-01.11) ships two migrations
with readers only (`AllowSupportVariantsOnExerciseAdditions`,
`AddDebuggingStagesToDailyResponses`). Nothing writes a support variant, a
`support_mode` stamp or a frozen stage until CG-01.12 and CG-01.13, so this
release rolls back freely until then. Both `down` migrations refuse once a
request names a Guided or Independent variant or a response holds a frozen
stage. Once a later release writes System Design or Debugging rows, this
release is the rollback floor: older code cannot read those sets. See
[System Design and Debugging](../../docs/decisions/system-design-and-debugging.md#deployment).

CG-01.12 offers System Design and adds no migration. Deploy it while no set
is open, and let web and worker both finish before anything generates. Once
a Guided section exists, CG-01.12 is the rollback floor; the read-only
query that counts open Guided sets is in
[Deployment (CG-01.12)](../../docs/decisions/system-design-and-debugging.md#deployment-cg-0112).

CG-01.13 builds Debugging without offering it and adds no migration. It is
the first release that writes `debugging_stages`. Once a Debugging set
exists, frozen stage or not, CG-01.13 is the rollback floor; the read-only
check that must find no frozen stage and no Debugging set before a rollback
is in
[Deployment (CG-01.13)](../../docs/decisions/system-design-and-debugging.md#deployment-cg-0113).

CG-01.14 offers Debugging and adds no migration. It is the first release that
writes Debugging rows from the planner, Add and Setup. Production must
already run CG-01.13 or later on web and worker, and nothing is added, saved
in Setup or generated until both services finish this deploy.
Any Debugging section makes CG-01.13 the rollback floor; any Guided Debugging
section, queued Debugging Add, standing Debugging choice or Debugging finding
practice makes CG-01.14 the floor. The read-only queries, including
`SELECT count(*) FROM finding_practices WHERE section_key = 'debugging';`,
are in
[Deployment (CG-01.14)](../../docs/decisions/system-design-and-debugging.md#deployment-cg-0114).

This release renders stored System Design and Debugging rows on Today,
the submitted dashboard and History. It does not review a day that holds
one (its grading hooks raised `DormantKindError` before CG-01.13), expire a queued Add
request for one (`ExerciseAddition` checks its kind against the offered
kinds on every save), or re-save a stored level or lock for one (Setup
refuses the save while the stored value names the kind). Before rolling
back to this release, run these read-only queries against production. Any
`open_sets`, any queued or running request, or any user counted names
something that will stop working after the rollback. A set is open while
it is unsubmitted or while any of its active sections has no stored review,
since `ResponseReview` keeps a partial review and a retry builds its day
context from every active section, the System Design or Debugging one
included:

```sql
SELECT count(*) AS sets, count(*) FILTER (WHERE r.submitted_at IS NULL OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(COALESCE(e.section_order, to_jsonb(ARRAY(SELECT jsonb_object_keys(e.problem_set))))) AS active(key) WHERE r.ai_review IS NULL OR NOT r.ai_review ? active.key)) AS open_sets FROM daily_exercises e LEFT JOIN daily_responses r ON r.daily_exercise_id = e.id WHERE e.problem_set ?| array['system_design','debugging'];
SELECT status, count(*) FROM exercise_additions WHERE kind IN ('system_design','debugging') GROUP BY status;
SELECT count(*) FROM users WHERE section_kind_levels ?| array['system_design','debugging'] OR locked_section_kinds ?| array['system_design','debugging'];
```
