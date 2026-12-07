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
3. Upgrade or stop older queue consumers before enabling PR 3's recurring
   hand-out or web catalog producers. Both `default` and `provider_calls`
   need workers that recognize the new job classes. With compatible
   workers verified, deploy PR 3 web. To roll back below PR 3 before
   explicit settings exist, stop new web and recurring producers first,
   then drain the catalog jobs while compatible workers can consume them.
4. Verify the catalog and explicit-route readers on all web and worker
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

## Authenticated catalog and explicit-route readers

Each supported saved key gets an account-owned catalog. Native listings
establish which exact IDs the key can see. Public RubyLLM metadata and
provider endpoint documentation supply capabilities where the native API
does not. Public requests have fixed origins and carry no account data.
A title, model family resemblance, or a generic structured-output flag
does not establish support for the request Coding Gym sends. A listed
model can be compatible for some responsibilities and unverified or
incompatible for others. Listed lifecycle facts and snapshots that
disappear after a complete listing are separate. A failed or incomplete
listing keeps the last successful entries.

A successful key save discards the replaced connection's catalog under the
user lock. Setup bootstraps missing or stale catalogs, and the authenticated
catalog endpoint reads the current revision only. Manual refresh and the
recurring hand-out share the same cooldown and claim. The worker queues
only the account ID, provider and credential revision. It checks the owner
and claim before each page. It releases database row locks over the GETs,
then republishes under owner-first locks. A replaced or removed key, a
deleted account or a superseded claim drops the result. Discovery writes no
inference usage. The first catalog for a historical key initializes its
credential revision. An already running operation that captured the empty
revision can be superseded once; a later operation captures the new one.
Private model identifiers stored in catalogs and model
route fields are covered by filtering and account deletion.

A stored explicit route can use only its named provider, exact ID and
current own-key credential. The default is inherited where there is no
override. The provider transport checks the credential and catalog binding
before each HTTP attempt. A setting change leaves unrelated responsibilities
alone. Daily generation, Add and regeneration preflight both mandatory
responsibilities and compare their captured models and credentials at
commit. A setup refusal makes no draft call. A model-specific inference
denial marks that connection's entry unavailable. Subsequent lists
alone cannot establish that inference access returned. Re-saving the key
starts a new revision, which can be evaluated against a fresh list.
Credential and billing failures only count toward the generation hold
for the affected current generation or judge target. A hold from a previous
model or credential cannot block an otherwise eligible scheduled run.

Deploy the compatible readers on web and worker before enabling the Settings
writer. PR 3 is the minimum inference reader once explicit preferences exist.
A rollback also needs a supported way for learners to reset or replace a
saved choice. If reverting the Settings writer would remove that ability,
fix forward. Keep the schema and account deletion handling when rolling
back any release that has written catalogs or preferences.


## Default model and responsibility overrides

The AI models card in Settings offers one default and five optional
responsibility overrides. An omitted override inherits the default.
Provider defaults remain the mode for accounts without saved choices.
Resetting to that mode is a separate action in the same form.

The signed-in update validates the complete proposed selection under the
User lock. It compares a signed baseline of the preferences, the active
legacy provider named by Reset and saved connection identities. The
current revision's catalog decides which responsibilities each model can
serve. A stale form or an incompatible target leaves the whole prior
selection in place. Saving a preference makes no inference call.
A changed target clears a hold only if the hold no longer matches.

Key changes and model selection are separate. When a selected key is
removed, Settings still shows the saved target and allows repair or reset.
The runtime never substitutes another paid provider or model. Settings
serves private catalog details with `no-store`, and form parameters
are filtered. The catalog refresh and existing per-key save remain
metadata requests.
