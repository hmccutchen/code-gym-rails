# Multi-provider model routing

## Schema compatibility release

Keep the existing encrypted `users.api_keys` map, its timestamps and its
selected provider. The first release adds nullable columns with no runtime
consumer or backfill. Existing provider defaults, holds, routes, and
historical usage still follow their existing rules.

| Storage | Reserved use |
| --- | --- |
| `users.ai_model_preferences` | Explicit default and optional responsibility overrides. SQL NULL preserves the existing provider defaults. |
| `users.provider_credential_revisions` | Server-generated, opaque per-provider revisions, independent of keys and their save times. |
| `users.generation_failure_route` | Nonsecret route identity to associate a generation hold with the affected route. Existing hold fields stay in place. |
| `api_usages.requested_model` | Model identifier sent with a call. Existing `model` rows remain as recorded. |
| `provider_model_catalogs` | One row per owner and provider, a credential revision, nullable last-good entries, and refresh claim, timing and status. Stored values exclude keys, provider error bodies and prompts. |

The catalog's unique `(user_id, provider)` index also supports owner deletion.
The database cascades deletion and the account fate map records it. That lets
older processes delete an account against the new schema during a rolling
release. Later catalog writers must lock the owner before touching a catalog
row. The table has no application model or writer in the compatibility release.

## Release order and rollback

1. The web pre-deploy runs the additive migration. Verify it has completed
   and the database exposes the new fields and constraints before deploying
   the resolver. The worker startup check only verifies schema existence.
   Upgrade and downgrade acquire the affected existing table locks with
   `NOWAIT` before changing schema. A busy table aborts the migration.
   Retry in a quiet window so the migration never holds `users` while
   waiting for a usage insert that needs to check its user foreign key.
2. Deploy the routing and attribution code to web and worker after the
   schema release. Before the resolver relies on credential revisions for
   dispatch or retries, drain or fence any process that can change a key
   without updating its revision.
3. Verify the catalog and explicit-route readers on all web and worker
   processes before shipping settings writes. Drain or fence older
   processes and in-flight work that could ignore explicit preferences.

The migration can be reversed while the added fields are unused and the
catalog is empty. Its rollback refuses to drop stored data in any new
field or catalog row. If already in use, keep the schema and use compatible
application code. Once learners save explicit preferences, the minimum
application rollback version must honor those routes in web and worker.
Any rollout or rollback against production requires separate authorization.

## Central dispatch and attribution

`AiService.for` builds an account-bound operation. Each request resolves its
responsibility through `CallProfiles` and selects the operation's captured
binding. Legacy accounts inherit the active provider for every responsibility.
Fan-out transports retain the operation. Provider classes
still own their exact legacy wire settings. Metadata key checks and direct
development and calibration clients keep their existing paths.

The attempt guard runs inside the existing retry middleware. It rechecks the
owner and credential without the Rails query cache before each HTTP attempt.
Key writes rotate an opaque UUID. The saved timestamp and an in-memory,
account-bound HMAC also cover overlap with legacy writes. No credential or
HMAC is persisted with a route or serialized into a job. User and exercise
writers retain their existing lock order. The checks fence future attempts.
A request the provider has already received can finish and be billed. A
credential cancellation stops the generation pipeline before it can apply
the fallback for a transient judge failure.

Usage records the requested model and the provider's reported model when
available. Draft and judge provenance follows the actual attempt, including
retries. The review history label follows successful grading, including
partial review retries. Optional prose judging cannot change that label.
Existing pricing tables still supply per-call rates. A newly reported model
with no exact rate leaves cost unknown. Existing historical rows retain
their recorded values.
