# Provider model catalogs

A catalog is one account's last complete authenticated listing for one saved
credential revision. Replacing or removing a key discards old-revision
entries. Deleting the account cascades through the database. The catalog
filters its entries from record inspection and SQL bind logging.

Setup and the recurring hand-out call `RefreshProviderModelCatalogJob.request`.
The request takes the User lock, initializes a revision for an existing key
when needed, and reserves the catalog row. An accepted reservation enqueues
after commit. The job arguments name the owner, provider and revision.
Account deletion recognizes `user_id` and discards waiting work.

The job claims a reserved row under User then catalog locks and releases
both before contacting the provider. It checks the captured user credential
and claim before each page. On return it publishes under the same lock order
only when they still match. Duplicate jobs cannot claim a running row.
An expired reservation or claim can be replaced. A late result cannot
overwrite a newer claim. Publishing a discovery failure leaves the last
good entries and success timestamp in place.

The hand-out starts at minute seven and runs every fifteen minutes, in
batches of at most fifteen accounts missing catalogs and fifteen due
accounts. Each account is handled in one quarter-hour slot, assigned by
owner ID, so refreshes spread across the hour. A legacy secondary key
with no revision becomes discoverable on a Setup visit or when the account's
existing catalog is next due. Catalog I/O uses `provider_calls` at background priority. Automatic requests use a
one-hour attempt cooldown and refresh successful catalogs after one day.
Manual requests can refresh a current snapshot after two minutes. A
definitive model denial marks an exact target unavailable, cancels a listing
already underway and lets the bounded hand-out reconsider that catalog.
Queued work may still claim, since its listing starts after the denial.
