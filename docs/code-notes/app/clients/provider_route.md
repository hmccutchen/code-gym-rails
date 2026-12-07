# `ProviderRoute`

The learner entry point resolves the active provider through `AiProvider` and
reads that provider's key from the account's saved keys. An alternate route
needs that provider's own saved key and raises `SetupError` without one. The operation captures the account's
bindings and resolves each inference responsibility before dispatch. Legacy
accounts inherit the same provider for every purpose. The provider client
holds the credential privately and builds a separate transport for each
fan-out worker.

`Attempt` runs below Faraday's retry middleware. It looks up the current
owner and compares the captured credential before each attempt, including
retries. The lookup uses no Rails query cache and holds no row lock during
network I/O. A changed credential or a failed credential lookup stops the request. A rejected first
attempt records no usage. If an earlier attempt reached transport, one
usage row records the interrupted operation with unknown cost.

The shared response boundary accepts a bounded model ID from a native
envelope's `model` field. A value containing the active credential is discarded.
An absent or rejected ID leaves the sent ID as the
fallback. A provider can echo an alias without resolving it to a snapshot.
