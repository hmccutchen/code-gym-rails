# app/models/call_profiles.rb

`BY_PURPOSE` also assigns each inference purpose a learner responsibility.
`responsibility_for` reads that assignment. `fetch` returns only the wire
request settings, so the responsibility adds no provider parameter.

## Why a module of its own

A purpose's call settings and the timing built from them are the same for
every provider, so they live here rather than on `AiService` (#447). A model,
view or job that needs a worst-case call time reads this module and never
names a provider class: `DailyExercise::REGENERATION_DEADLINE`, the
dashboard's generation poll, Learn's write-up poll and the generation jobs'
concurrency durations all do. `AiService.request_for` builds each request from
`BY_PURPOSE`, and each provider's Faraday connection and `RETRY_OPTIONS` take
their timeouts and retry counts from here. `AiProvider` keeps only facts that
do vary by provider, such as a provider's own quota day.

## `OPEN_TIMEOUT`

The longest `#review` chain must stay under
`DailyResponse::REVIEW_CLAIM_STALE_AFTER`, and `ai_service_spec` asserts it.

## `KEY_CHECK_OPEN_TIMEOUT`, `KEY_CHECK_READ_TIMEOUT` and `KEY_CHECK_TOTAL_SECONDS`

Setup's key check runs inside the `PATCH /setup` request, so a person is
looking at a page that has not answered yet. The open timeout (3) bounds
the connect and the read timeout (5) bounds each single read, which is not
the whole reply: Net::HTTP starts the read timeout again on every read, so
a reply that arrives a byte at a time can outlast it many times over.
`KEY_CHECK_TOTAL_SECONDS`, their sum, is the bound on the whole check,
which `AiService#check_key` enforces around the GET. There is no retry. A list-models
call returns a short list and generates nothing, so a provider that needs
longer is having trouble, and the key is then saved unchecked with a
warning. These are kept apart from `OPEN_TIMEOUT` and `READ_TIMEOUT`, which
are sized for a worker waiting on generated text.

## `GENERATION_READ_TIMEOUT` and `SHORT_GENERATION_READ_TIMEOUT`

A day's draft runs on the worker and can wait for `GENERATION_READ_TIMEOUT`.
`SHORT_GENERATION_READ_TIMEOUT` bounds the calls that write one thing: a
one-section retry (`RETRY_READ_TIMEOUT`) and a concept reference
(`CONCEPT_REFERENCE_READ_TIMEOUT`).

## `CONCEPT_REFERENCE_READ_TIMEOUT`

Set above `READ_TIMEOUT` so the call counts as long-running, which makes a
timeout final instead of retried into duplicate spend.

## `REVIEW_READ_TIMEOUT`

The slowest measured grades took about 80 seconds. Being above `READ_TIMEOUT`
also makes a timeout final instead of retried and billed again.

## `RETRY_MAX` and its neighbours

Every provider's `RETRY_OPTIONS` is built from `AiService::BASE_RETRY_OPTIONS`,
which reads this policy, so the timeout budgets read one number.

## `.call_budget_seconds`

A poller must pass the same read timeout as the call it waits on, or it waits
too little.

## `.worst_case_call_seconds`

Counts every attempt even when the read timeout is final, since a 429 or a 5xx
still retries.

## `DUCK_RESPONSE_MAX_TOKENS`

A budget, not an enforcement mechanism. It is one ceiling for every reply,
since a reply type the client declares can't be trusted.

## `CONCEPT_ALTERNATE_MAX_TOKENS`

Free prose has no largest valid reply to derive a cap from. Passing any
`max_tokens` also turns extended thinking off, which is why the call keeps a
cap at all. The cap was 500 until a reference with a long code example failed
three times in a row in production, each about five seconds in, which fits a
reply cut off at the cap: two short paragraphs with a code fragment can pass
500 tokens. The cap now leaves three times that room, and the prompt's "two
short paragraphs" stays the real bound.

## `PSEUDOCODE_CRITIQUE_JSON_OVERHEAD_TOKENS`

The critique cap is derived from the largest valid critique, because a flat cap
truncated the longest valid replies mid-JSON.

## `DIFFICULTY_ASSESSMENT_JSON_OVERHEAD_TOKENS`

Both margins in the difficulty cap are chosen, not measured. A cap that is too
tight loses the note silently.

## `LEARNER_ITEMS_MAX_TOKENS`

Derived from the longest extraction reply the merge can use:
`LearnerItemsReply::MAX_REPLY_CHARS`, a repeat for each of the five open
items plus the three new items a day may add, each with a label, a term and
five references at their limits. A flat 700 could cut that reply off
mid-JSON, and the whole call then failed. `PROSE_CHARS_PER_TOKEN` is the
difficulty cap's chosen 2.5 characters a token, shared, and
`call_profiles_spec` builds the worst-case reply from the longest concept,
bucket and section key to hold the character margins in
`LearnerItemsReply` to the vocabularies. At an assumed 60 output tokens a
second, the cap's 2,124 tokens take about 35 seconds, inside `READ_TIMEOUT`.

## `JUDGE_MEASURED_MAX_OUTPUT_TOKENS`

The largest finished section-judge reply measured in production, in output
tokens: 654, from `claude-sonnet-5-5`, over 47 `judge_section` usage rows from
2026-10-05 to 2026-10-30 (39 Sonnet, 8 OpenAI, whose largest was 163), none of
them truncated (#639). It counts finished replies only. The triage reply
behind #639 was cut off at 1,200, so the true largest reply is at least that,
and 654 is a floor, not a bound. `ai_service_spec` asserts `JUDGE_MAX_TOKENS`
holds three times it, a margin the owner chose rather than one the data sets. A later measurement past a third of the cap needs a decision about
the cap, not just a new number here.

## `JUDGE_MAX_TOKENS`

Raised from 1,200 to 2,000 after one reply in the first `code_review` triage
run (2026-10-30) passed 1,200 and fell back as `truncated`, so its section
would have shipped unjudged (#639). An `edit` verdict writes back every prose
field it rewrites, so the reply grows with the section's prose, not its rung,
and one cap serves every rung. Three times the measured largest reply, rather
than the review judge's four, was chosen to keep a full reply inside
`READ_TIMEOUT`: at an assumed 60 output tokens a second for Sonnet, which
nothing in the repository measures, 2,000 tokens take about 33 seconds. The
cap doesn't enter the judge's worst-case call time, which comes from the
timeout and the retries alone, so the regeneration deadline that reserves it
is unchanged. A reply slower than assumed times out and falls back the same
way a truncated one does. The judge is billed only for the tokens it writes,
so the room costs nothing until a reply uses it. Passing the cap turns
thinking off on Claude; Gemini sends its minimal level, and the OpenAI judge
route keeps low effort under its reasoning allowance.

## `REVIEW_JUDGE_MEASURED_MAX_OUTPUT_TOKENS`

The largest prose-judge reply measured, in output tokens. `ai_service_spec`
asserts `REVIEW_JUDGE_MAX_TOKENS`' headroom over it. A later run that measures
more than a quarter of the cap needs a decision about the cap, not just a new
number here.

## `REVIEW_JUDGE_MAX_TOKENS`

Review output is unbounded, so a long review can still fall back as
`truncated`. Passing this cap turns thinking off.

## `BY_PURPOSE`

A purpose's token cap, read timeout, caching, single attempt and allowed
truncation are facts about the purpose, so they live in one row per purpose
instead of at each call site. The values are the named constants above, so
the timeout budget specs and the notes on each constant still apply.
`ai_service_request_spec` holds the keys equal to `ApiUsage::PURPOSES`.
`provider_request_characterization_spec` fails if a row changes the body its
purpose sends to any provider, which covers the token cap and caching. The
read timeout, single attempt and allowed truncation appear in no body, so
`ai_service_request_spec` pins them, by driving each purpose's real caller and
comparing the request it sends with the settings its call site passed before
the profiles existed.

## Catalog compatibility

Model compatibility reads the same profiles for output caps and grouping.
The schema flag marks the purposes that send a native structured response
format. The inference request builder receives the profile without this
catalog metadata. Prompt-directed JSON uses the existing validation paths.
