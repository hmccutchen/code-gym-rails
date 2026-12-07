# ModelDiscovery

`ModelDiscovery.list` reads only the saved credential's native model
listing with an authenticated GET to its existing fixed model-list URL.
The refresh service passes a recheck block before each page. Discovery
never requests inference, writes usage, or reads prompts or learner work.

Anthropic requests the `2026-10-21` Models API independently of the existing
Messages API version. The lifecycle filter includes retired IDs so history
can distinguish a known retirement from an ID missing from a complete
listing. The decoder keeps the official structured-output, thinking and
effort settings when present. A scheduled retirement timestamp is advisory
while Anthropic still describes the model as deprecated. The API uses the
last returned ID as its next-page cursor.
[Anthropic Models API](https://platform.claude.com/docs/en/api/models/list)

Gemini lists the documented `models/` resource names and passes its opaque
page token back as a query parameter. Only the model's resource prefix is
removed. Native generation methods are evidence about those methods.
`generateContent` coverage alone says nothing about Interactions.
[Gemini Models API](https://aistudio.google.com/api-reference/models)

OpenAI returns a complete one-page list, which provides the exact IDs and
can provide a planned shutdown date. It provides no positive evidence of a
Responses format or cap by itself.
[OpenAI Models API](https://developers.openai.com/api/reference/resources/models/methods/list)

The client reads only a capped number of complete pages within a total
time, byte and row budget. It rejects missing pagination markers, duplicate
IDs, repeated cursors, redirects, and invalid required rows. It uses a
separate Faraday connection with no automatic redirect or request retry,
streams replies under the byte cap, and exposes only a failure category.
Keys are sent in headers. An ID, display name or cursor that echoes the
key cannot enter the projection. Unknown optional fields supply no evidence.

`ModelDiscovery::PublicCatalog` uses the credential-free RubyLLM feed to
enrich exact provider and model IDs. It keeps a bounded projection of names,
modalities, model limits, reasoning options, deprecation hints and standard
text rates. Rates describe the feed's standard tier and stay separate from
recorded inference charges. `ModelDiscovery::PublicSource` keeps the last
good snapshot in Solid Cache, checks its age, conditionally revalidates with
ETag when available, and uses a shared cooldown to bound retry traffic.
An unavailable source leaves the last good projection usable while cached.
A cold failure returns nil. The public request sends no account data,
credentials or exact model IDs.
[RubyLLM catalog](https://rubyllm.com/models.json)
