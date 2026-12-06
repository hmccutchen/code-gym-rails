# ProviderRoute

`AiService.for` captures one account's routes before running an inference
operation. An account with Provider defaults uses the existing active
provider, purpose-specific controls, and trial credential rules. For an
explicit account, each responsibility uses the exact model and its own
saved credential. The current credential's catalog must attest to the
model's compatibility with that responsibility.

The explicit operation has an orchestration service with no transport.
Each dispatched call opens only the binding for its purpose. Missing or
unsupported bindings stay recorded as setup failures for their purposes,
so an unconfigured optional path can coexist with a usable grading or
assistance route. Generation preflights its draft, retry and judge before
sending a draft. The judge runs independently through its own binding.

`Attempt` runs below Faraday's retry middleware. It reads the current
owner, matches the captured credential, and rechecks explicit model
compatibility before each attempt, including retries. It uses no Rails
query cache and holds no row lock during network I/O. A refusal before the
first send creates no usage. If an earlier attempt reached transport,
one usage row records the interrupted operation with unknown cost. The
operation keeps its captured targets while they remain usable.

The response boundary prefers a validated provider-reported model ID and
otherwise records the sent ID. A provider can echo an alias without
resolving it to a snapshot. For an explicit OpenAI route, a 404 with
`model_not_found` updates that exact catalog entry for the captured
credential revision and leaves it due for refresh. Generic 404s and
permission errors supply no retirement evidence.
