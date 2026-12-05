# `ProviderRoute`

The learner entry point resolves the active provider and credential through
`AiProvider` and `ProviderCredential`. The route holds the account and
an in-memory credential identity. The provider client holds the credential
privately and builds a separate transport for each fan-out worker.

`Attempt` runs below Faraday's retry middleware. It looks up the current
owner and compares the captured credential before each attempt, including
retries. The lookup uses no Rails query cache and holds no row lock during
network I/O. A changed credential stops the request. A rejected first
attempt records no usage. If an earlier attempt reached transport, one
usage row records the interrupted operation with unknown cost.

The shared response boundary accepts a bounded model ID from a native
envelope's `model` field. An absent or rejected ID leaves the sent ID as the
fallback. A provider can echo an alias without resolving it to a snapshot.
