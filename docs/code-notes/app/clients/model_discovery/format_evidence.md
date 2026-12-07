# ModelDiscovery::FormatEvidence

Endpoint access and generic structured-output metadata do not establish the
format a judging request sends. Two fixed public source documents carry exact
format examples. The client reads these documents with the shared bounded
cache and passes model identifiers and format facts to the catalog.

The OpenAI source is the JSON mode section of the Structured Outputs guide.
The parser requires a TypeScript Responses request with a literal model ID
and the JSON object response format in that same request. Examples for
Chat Completions and examples that send a native JSON Schema do not qualify.

Gemini examples must target the version of Interactions Coding Gym uses.
The parser reads REST command arguments as text and validates the request
JSON without executing any command. It accepts a text response format with
a JSON MIME type and schema. The May 2026 format revision became the
headerless REST default on May 26. Google stopped honoring the revision
header on June 8. A guide example specifying that revision therefore
matches Coding Gym's current request. Malformed examples supply no evidence.

These sources prove only the format that appears in a documented example.
A compatible route also requires authenticated availability, endpoint
evidence, text limits and safe controls. Source coverage can leave available
models unverified for judging. Claude's native Messages capabilities
supply format evidence independently of these documents.

[OpenAI JSON mode](https://developers.openai.com/api/docs/guides/structured-outputs#json-mode) · [Gemini structured output](https://aistudio.google.com/docs/structured-output) · [Gemini API migration](https://aistudio.google.com/docs/interactions-breaking-changes-may-2026)
