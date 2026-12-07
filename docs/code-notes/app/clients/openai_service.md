# app/clients/openai_service.rb

## `RETRY_OPTIONS`

Built from `AiService.retry_options`, retrying 429, 500, 502, 503 and 504.
Retry statuses match on the status alone, so a 429 for an exhausted quota
(`insufficient_quota`) is retried like a rate limit before
`#raise_if_out_of_credit` turns it into a `BillingError`.

## `#read_result`

It joins the `output_text` parts through `AiService#joined_text`, so an `output_text` part whose text is an object, a list or a number leaves the reply with no text, and the caller raises `InvalidResponseError` (`docs/code-notes/app/clients/ai_service.md`).

## `#read_usage`

`input_tokens` includes the cache reads and writes in `input_tokens_details`,
so the uncached input is what is left after both, through
`UsageCounts#uncached`. Cache counts that add up to more than the input total
floor the input at 0 and mark the counts unknown, as does any count, or an
`input_tokens_details`, present but malformed
(`docs/code-notes/app/clients/usage_counts.md`). A missing or null `usage`,
`input_tokens` or `output_tokens` marks them unknown too; an absent
`input_tokens_details`, or either count inside it, reads as 0.

## Explicit models

The selected model uses the catalog's Responses controls. A model
with no verified reasoning control is selected only when the catalog
establishes the request can omit the reasoning parameter.
A 404 with the model-specific `model_not_found` code marks the exact
credential-bound target unavailable. Other HTTP failures keep their
existing classification.

The compatibility policy reads the existing mandatory judge reasoning
allowance from this adapter. An explicit judge can reuse that allowance
when the exact Responses JSON-object format, low effort and complete
output and context budgets are verified. The route keeps the adapter's
existing no-timeout-retry behavior for calls with an allowance.
