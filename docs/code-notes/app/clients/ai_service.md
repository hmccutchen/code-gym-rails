# app/clients/ai_service.rb

## Optional finding evidence

An internal caller can opt the existing section-grade call into finding-source citation or supply a target from the generation judge. Fresh grading services retain the same provider operation and purpose. Their sensitive request carries only the instruction applicable to that section. Ordinary reviews discard unsolicited optional fields, and an invalid optional result has no effect on the grade. The specialized PR Review keeps its own contract. See the [source gate](../models/finding_source.md) and [target evidence](../models/finding_target_grade.md).

A submitted immediate attempt uses the same grading responsibility and review timeout. Its sensitive request carries the public task, frozen answer and criterion. Dispatch requires enough time for the review within the claim. The lifecycle saves only verified feedback from that request. See [immediate finding assessment](../models/immediate_finding_grade.md).

## Error classes

`RateLimitError` is a 429 that survived Faraday's own retries.

`NetworkError` covers a call that got no HTTP answer and did not time out: a
refused connection, a reset or a DNS failure. `TimeoutError` is kept apart from
it so callers can explain a timeout in the user's terms instead of showing
Faraday's socket message.

`InvalidResponseError` means malformed JSON or the wrong shape. That is usually
a bug in our prompt or schema, not something the user can fix.
`TruncatedResponseError` is the reply that hit the output token cap; it has its
own name so the unfinished JSON doesn't read as a generic parse error.
`RefusalError` is a safety refusal, a 200 with no text, named so it isn't
misread as an empty-response parse error.

`UnsupportedRouteError` is a configuration mistake, such as a capped call to a
model that can't turn thinking off. It subclasses `Error` so the existing
rescues catch it.

## `RETRY_TIMEOUT_GUARD`

A timeout on a long-running call is final: the provider has likely finished and
billed the work, so a retry pays twice.

## `BASE_RETRY_OPTIONS`, `.retry_options` and `#provider_connection`

The three providers retry and connect the same way, so the shared part lives
here once. `BASE_RETRY_OPTIONS` holds the backoff and the retry limits from
`CallProfiles`, and `.retry_options(retry_statuses:)` adds the statuses a
provider retries; each subclass keeps the result as its own `RETRY_OPTIONS`.
`methods: []` sends every retry decision through `retry_if`
(`RETRY_TIMEOUT_GUARD`), since faraday-retry retries a listed method without
asking `retry_if`. `#provider_connection(retry_options, headers)` builds the
Faraday connection with the default timeouts from `CallProfiles`, the
subclass's auth headers, a JSON content type and that retry middleware. Each
subclass's `#build_connection` calls it with its own `RETRY_OPTIONS` and
headers.

Learner calls bind a `ProviderRoute` when the operation starts. Each child
client inherits that binding. Faraday guards attempts after the retry
middleware, so rotating a key while a retry is pending stops further sends.
Direct development and calibration clients can still use their explicit key.

## `MAX_GENERATED_CODE_LENGTH`

Provider output is rendered into the page, so it is bounded at the boundary.

## `Request` and `Request.build`

One value carries everything a provider call needs, so a new setting is one
new field here, read by the providers that use it. `Request.build` fills the
defaults a call gets with no profile (`CallProfiles::READ_TIMEOUT`, no token cap, no
caching, retries on, truncation fatal) and takes any setting. Tests and
scripts use it when they need settings no profile has, such as a
`duck_thread` request with truncation left fatal. `.request_for` is its one
caller under `app/`, and `ai_service_request_spec` holds that. A caller that
changes one setting on a built request uses `Data#with`, as
`script/gemini_structured_output_check.rb` does for `single_attempt`.

## `.request_for`

A call site names its purpose and passes only the values that change per
call: system, prompt, history and response schema. The schema is per call
because `judge_section`'s depends on the kind. Every other setting is the
purpose's profile. The responsibility is available through `CallProfiles`
and stays out of the provider wire request. An unknown purpose raises at
the call site.

## `MAX_LADDER_GUIDANCE_CHARS`

When mid-level was added, the tested ceiling rose from 48,000 to 54,000 characters.
That historical day-shape measurement was 53,632 characters with four levels
against 45,270 with three, using maximum-length rungs: 8,362 more characters
in the largest possible block. The constant checks the budget; it neither
pads nor truncates a prompt.

Per-generation spend depends on actual rung text, targets and provider
tokenization. As an illustrative estimate only, at three characters per token
the maximum-block increase is about 2,787 input tokens, or $0.011 for one
uncached Opus 5.5 draft at $4 per million input tokens. That is not a measured
token count or a dollar ceiling. Shorter rungs and shared levels reduce the
block. A kind without ladder guidance still sends its shared standard and
concrete expectation; every planned kind is listed. Reference rewrites also
generate one additional rung, whose actual output-token cost is unmeasured.
The historical #718 measurement and its bounded customized-shape scope live in
`docs/decisions/kind-difficulty-expectations.md`; the estimate above describes
the earlier mid-level addition, not #718.

## `MAX_CONCEPT_GUIDE_LENGTH`

Catches a runaway response: several times the two short paragraphs per field
the prompt asks for.

## `RAW_SNIPPET_LIMIT`

Keeps exception messages, which reach flash alerts and error trackers, free of
large provider output.

## `.provider_key`

nil only on a bare subclass, such as a spec double, whose usage rows then carry
no provider.

## `#generate_judged_exercise`

The one way the app generates a set: draft, then judge (#703). A
single-stage method (`#generate_exercise`, `#generate_unjudged_exercise`)
used to sit beside it for weekend sets. Once every day was judged, only a
measurement script called it, so it went. A script that wants a draft alone
calls `ExerciseDraft.call` with `#exercise_draft_provider`.

## `#review_grading_provider`

Hands `ReviewGrading` the provider calls and prompts it needs as callables, the
way `#judged_generation_provider` does for `JudgedGeneration`. It is public,
unlike that sibling, because `ReviewGrading`'s specs and
`script/model_comparison.rb` build a provider from a service they hold; the
struct carries bound methods and two flags, never a key. The fan-out and
every per-section rule live there; this class keeps the prompts and the calls.

## `#generate_concept_reference`

A reference is cached by (concept, language) forever, so an unusable required
field rejects the reply and keeps any existing reference for a later retry.

## `#generate_concept_ladder`

The ladder-only call a ladder press makes once a reference exists (#800).
Unlike the full write-up, where the ladder is optional, every rung is
required here: a ladder is all this call is for, so a missing, blank or
overlong rung raises `ProviderError::InvalidResponseError` and the job records
it as a visible failure. It returns exactly `ConceptReference::LADDER_FIELDS`,
so nothing else in the reply can reach the row.

## `#explain_concept_differently`

`reference.language` is a `ConceptBucket`, so `LanguagePrompts.for` also resolves the
language-independent buckets here.

## `#explain_differently`

Returns a plain string, not JSON: there is nothing to parse, and
`parse_json_object` would only add a way to fail.

## `#labelled_duck_response`

The duck call under `DUCK_NARROWING`. It shares `#duck_call` with
`#duck_response`, which keeps today's arguments and its plain string, so the
switch-off path and its specs are untouched. This one asks `DuckPrompt` for
the label line, passes `narrow:` through, and returns a `DuckReply` built
from the reply and its `truncated` flag, so a cut-off reply carries no label.
It reads no switch and no thread state: `DuckAnswer.ask` reads the switch
and decides the gate and the history.

## `#critique_pseudocode`

`gaps_found` is a typed boolean because a malformed response also normalizes to
an empty list, so the list alone can't tell "no gaps" from "unreadable".

## `#translate_pseudocode`

Round 2 is one call, always available, and never gated on round 1's outcome.
The code is normalized before it is measured, since NFC normalization can
lengthen a string past `UserText.tagged`'s cap downstream. Code over
`MAX_GENERATED_CODE_LENGTH` is rejected, never truncated: cut code no longer
matches the plan it is graded as, and raising keeps the round retryable.

## `.error_code_for`, `.failure_code_for` and `.judge_fallback_reason`

Class methods so `JudgedGeneration` and `ReviewGrading` name failures the same
way this class does. Each reads the code from the error's own class (see
`docs/code-notes/app/models/provider_error.md`). `.judge_fallback_reason`
keeps the cases that are not about a `ProviderError` class: a verdict the
judge's reply failed (`invalid_output`), a Ruby `Timeout::Error`, and a bare
`ProviderError` with a status, which reads as `http_<status>`.

## `#log_failure` and `#invalid_reply!`

`#log_usage` calls `#log_failure` first, so a call whose usage row gets a
`failure` code, whether it raised before a reply or returned a refused,
errored or cut-off one, writes one `[provider_failure]` warning beside that
row. The line holds the purpose, provider, routed model, HTTP status and
`failure` code, so three 503s from one endpoint can be told apart in the
request logs. It never holds the key, prompt, reply text or an answer-key
field.

A reply that arrives whole but can't be read keeps `failure=nil` on its
single usage row, because the row is written before reply validation. The
shared readers (`#text_or_raise`, `#parse_json_response`,
`#parse_json_object`) refuse a blank reply, unparsable JSON or a JSON value
that isn't an object through `#invalid_reply!`. The JSON readers forward
the dispatched reply metadata through explicit `reply:` arguments to that
check, as do `AiService`'s own
field checks: a concept reference, ladder or recognition guide missing a
field, a pseudocode critique with no usable flag or gaps, a translation
that is too long, a review variant the grader refuses, and the recall and
immediate finding grade checks.

Each refusal writes one `[provider_failure]` warning with the reply's
subject in place of the purpose and `failure=invalid_response`, then
raises. The warning names the provider that actually dispatched the call,
its routed model (`requested_model`) and reply HTTP status, including when
an alternative route uses another provider. It does not take the provider
from the orchestration client's class or the model from provider-reported
text. Explicit routes redact the model as `[FILTERED]` and suppress invalid
JSON excerpts and parser causes. The diagnostic does not dispatch another
call or write or update a usage row. `#write_failure_line` remains the one
home of the warning's format.

`AiService` also wraps `ExplanationReply.parse`, `DuckReply.read` and
`LearnerItemsReply.parse` in a private helper after the shared JSON or text
reader succeeds. It rescues only `ProviderError::InvalidResponseError`,
uses the common warning formatter with a fixed subject and the dispatched
reply metadata, then uses bare `raise` to preserve the same exception. A
shared-reader failure therefore logs once, before the model reader runs.
The models gain no logging responsibility.

Generation runs its supplied ingest block through the same wrapper after
JSON parsing. Terminal `InvalidResponseError` refusals, including its
`UnusableSectionError` subclass, log once and re-raise unchanged. A section
refusal recovered by ingest keeps the existing `[unusable_section]`
diagnostic and adds no provider failure. Judge verdict readers remain outside
this diagnostic boundary.

A `duck_thread` reply cut off under `allow_truncated` is shown as a partial
reply, so it gets no failure code and no line.

## `#judged_generation_provider`

Hands over callables, so neither `judge_section` nor `retry_section` has to
join this class's public API. Each closes over the generation's deadline and
passes it to `#call_and_log`, which checks it after the request is built, since
a retry's ladders and prompt can spend the time the check would have allowed.
`ExerciseDraft.retry_section` passes the deadline less a judge's worst case,
so its re-judge still has room. `judge_identity` names this provider and the
model `#model_for("judge_section")` reads, for the solves `JudgedGeneration`
hands back.

## `#model_for`

The public reader for the model a purpose routes to, backed by each
subclass's private `routed_model` (and so its `route_for`). The jobs read the
draft model through it and the judge's identity is built from it, so nothing
parses a model name out of `ApiUsage`. `FakeService` answers `"fake"`, the
model its replies report.

## `JudgedSet`

`solves` defaults to an empty list, so a set built without a judge (the job
specs' stand-ins) carries none. `plan` is the `DailyPlan::Result` the draft
used, handed back so an Add commit can check a requested Code Review type
that leaves no marker on its section; it defaults to nil, and a nil plan
fails that check.

## `#exercise_draft_provider` and `#generation_prompt`

`#exercise_draft_provider` is public, as `#review_grading_provider` is, so a
script can draft a set without judging it. A draft always runs on the
`generate_exercise` profile's timeout.

`ExerciseDraft` does the drafting and reaches this class only through the
provider's callables. `#generation_prompt` is the one place a
`GenerationPrompt` is built: it binds `#annotate_retention_concept` as the
retention callable, which stays here because `RealSource` lists it as a
curated excerpt. The `prompt` callable calls the method each time rather than
capturing it, so `script/forced_concept_drafts.rb` can wrap the factory on one
service instance to add a line to that instance's prompts alone, and the
override never reaches `GenerationPrompt` itself. `#generate_problem_set` is
the `generate` callable: it builds the request, calls, and parses the reply
with `log_raw: false`. It forwards an optional ingest block, invokes it with
the parsed hash inside `#read_model_reply` while dispatch metadata is
available, and returns its result. Without a block it returns the parsed
hash. Script adapters must forward the block; measurement adapters tally raw
parsed output before invoking it. `#record_suggested_concept` is the
`record_suggestion` callable, kept here so a script's subclass can override it.

## `#normalize_optional_reference_fields!`

Optional fields are rendered into pages and prompts, so anything other than a
bounded String becomes nil instead of raising.

## `#log_pseudocode_critique`

Logs counts and flags only, and pairs with
`ResponseReview#log_pseudocode_diagnostics` by user id and date.

## `#text_or_raise`

A blank response would fail a validation outside `rescue ProviderError` and
give the user a raw 500.

## `#annotate_retention_concept`

Names the sections that can host the concept today; otherwise the model
guesses, and ingest records a false miss. It returns nil when no section today
can host the concept, and `GenerationPrompt#retention_block` drops it from the
prompt (`filter_map`). It stays here while the rest of the template lives in
`GenerationPrompt`: `RealSource::APPLICATION_CODE` lists this method as a
curated excerpt, so moving it would change exercise content and the
source-history identity keyed on its path and name.

It asks `DayHosts`, the planner's own rule, built with the day's
`code_review` mode and trap and with each section's rung, so the hosting
conditions live in one place: the planning-host hook, the bucket the check
records under (`cm.language`) and the trap's withheld concept. It reads
vocabularies in the day's language, not `cm.language`, since
`ConceptVocabulary::LANGUAGES`' "architecture" entry would report false
hosts. The planner passes no rungs and gets the strictest list, which every
rung's vocabulary contains on every mode and trap (`day_hosts_spec`). So,
given the same trap, the prompt may name one more host than the planner
counted, never fewer: a tradeoff concept on a `principal_engineer`
`design_comparison`.

## Review day context (`sections = keys.map`)

"rounds" goes to every key so the assembler needn't branch on which kind reads
it.

## `INFRASTRUCTURE_ERRORS`

Read by `ReviewGrading` and `JudgedGeneration`. Tagged like provider errors so the other sections still save. It does not
include `StandardError`, which would hide real bugs behind a retry.

## `#call`

The template every real provider runs: post the body the subclass's
`request_body` builds, raise through its `raise_for_status` on a failed
status, parse the envelope, read the result through its `read_result`, and
add `http_status`. These steps are the same for every provider, so they live
here once. `#post` sets the request's read timeout and puts `long_running`
and `single_attempt` in the Faraday context, where `RETRY_TIMEOUT_GUARD`
reads them; `OpenaiService` overrides `#long_running?` for a route
reasoning within an allowance. A Faraday timeout becomes `TimeoutError` and
any other Faraday error `NetworkError`, both naming the provider.
`FakeService` overrides `#call` itself, since it makes no HTTP request.

## `.check_key` and `#check_key`

A second template, for Setup's key check
(`docs/decisions/per-user-api-keys.md`, "A key is checked when it is
saved"). `.check_key(provider_key, key)` is how a caller reaches it: it
finds the provider in the registry and refuses one that is not available,
the gate `.for` applies, so Setup has one way in and names no subclass. A
pasted key belongs to no user yet, which is why it does not go through
`.for`. The instance method makes one GET to the subclass's `MODELS_URL` on a connection of
its own (`#key_check_connection`): the subclass's `#auth_headers`, the short
`CallProfiles::KEY_CHECK_*` timeouts, and no retry middleware, since a
person is waiting on the page. It shares nothing with `#call` or
`call_and_log` on purpose: there is no prompt, purpose or `Request`, and it
writes no usage row.

The GET runs inside `Timeout.timeout(CallProfiles::KEY_CHECK_TOTAL_SECONDS)`.
Faraday's timeouts bound the connect and each read, never the whole reply,
and the check holds a web thread. `Timeout` is safe here because the
connection is made for this request and dropped after it.

It returns a result and raises nothing: any `StandardError`, the timeout
included, is `:unanswered`. A `Faraday::Error` or `Timeout::Error` is the
provider not answering and is logged at info; any other class is a bug in
the check and is logged at error level, so it shows up in production logs
while the person still gets their key saved. `#key_check_result` reads a 2xx as
`:accepted`, the subclass's `#key_rejected?` as `:rejected` (a 401 here;
`GeminiService` adds its 400 naming `API_KEY_INVALID`), a 403 as
`:refused`, and everything else as `:unanswered`.
A 403 is kept apart from a rejection here, unlike in
`#raise_if_key_rejected`, because Setup stores the key after one.

`#log_key_check` writes the provider, the result and the status or error
class. It never writes the response body or the error's message: a bad-key
body can quote the key, as OpenAI's does. `FakeService` overrides
`#check_key` to answer `:accepted` with no connection.

## `.skip_key_check`

What Setup calls in place of `.check_key` when a person saves a rejected
key without checking. It makes no request. It still looks the provider up
through `.key_check_provider`, so the availability gate holds on both
paths, and it writes the `result=skipped` line through `.key_check_tag`,
which the instance's `#log_key_check` also uses, so the `[key_check]`
prefix is written in one place. It returns `:skipped`, which is not in
`KEY_CHECK_RESULTS`: that list is what a check can answer.

## `#parse_provider_envelope`

Callers rescue `ProviderError`, so a body that is not a JSON object (an HTML
page, a cut-off reply) must arrive as one.

## `#extract_provider_message`

Every provider nests error detail as `{"error": {"message": ...}}`. Each
provider's `raise_for_status` parses the body once through `#error_envelope`
and passes the resulting hash here, so the body is never parsed twice. A
missing or blank message falls back to `fallback`, and so does a message that
is not a string: a hash or an array would otherwise reach `ProviderError` and
show up as its `inspect` text. `#error_envelope` returns an
empty hash for a body that is not JSON or whose `"error"` is a string or an
array, as in a 500 reply of `{"error":"upstream down"}`, so those fall back
too. Reading the message with `dig` raised `TypeError`, which escaped
`call_and_log` without writing a usage row.

## `#object_field`

Returns the named field when it is a JSON object and an empty hash otherwise.
`#error_envelope` and each provider's `read_result` read nested reply fields
through it (OpenAI's `incomplete_details`, Claude's `stop_details`), because `dig` or `[]` on a
string a provider sent in place of an object raises `TypeError` or
`NoMethodError`. Neither is a `ProviderError`, so the call escaped
`call_and_log` without its usage row. Each field is optional, so an unreadable
one reads as absent: no cache counts, no content-filter reason, no refusal
category. The `usage` object and OpenAI's `input_tokens_details` follow the
same rule through `UsageCounts#object`, which also marks the call's token
counts unknown when the field is present and is not an object
(`docs/code-notes/app/clients/usage_counts.md`).

## `#object_list` and token counts

The same rule for the two other shapes a reply field takes (#761).
`#object_list` returns the Hash elements of a field that is a JSON array, and
an empty list for anything else. Claude's `content`, Gemini's `steps` and each
step's `content`, and OpenAI's `output` and each message's `content` go
through it, so a string, number or object in place of the list, or a bare
string or number among its elements, no longer raises in `read_result`. A reply
left with no text block returns empty text: `call_and_log` writes its usage row
as for any reply, and the caller's `#text_or_raise` or `#parse_json_object`
raises `ProviderError::InvalidResponseError`, as it already did for a reply
with no text.

A token count reads as itself only when it is a JSON integer from 0 to
`ApiUsage.max_token_count`, and as 0 otherwise, the same as a missing count.
Every token count each provider reads goes through `UsageCounts#count`, which
replaced `#count_field` (#770), so the result hash
always carries integers and the `.to_i` calls in `#log_usage`, `.cost_usd` and
`#raise_for_reply!` never see a hash or array. A numeric string or a float
also reads as 0: the providers document integer counts, so either shape is as
malformed as a hash, and guessing at it would put a made-up number in a usage
row. The upper bound is the largest number the usage columns hold, read from
the schema by `ApiUsage.max_token_count`. A larger count raised
`ActiveModel::RangeError` while the row was saved, and a negative one stored a
negative count and inflated the input count it was subtracted from. Reading a
present but malformed count as 0 still leaves a row that looks like a real,
smaller call, so the call's counts are also marked unknown and a Claude row
stores a null cost (`docs/code-notes/app/clients/usage_counts.md`).

Two counts that each fit can still add up to more than a column holds, such as
Gemini's output and thought tokens. `UsageCounts#sum` reads such a total as 0
and marks the counts unknown, so the row is still written. `#log_usage` also
rescues `ActiveModel::RangeError` as well as `ActiveRecord::ActiveRecordError`
as a backstop: if a total ever reached it, the row would be lost and a warning
logged, but the reply would still reach the caller.

## `#string_field`

Returns the named field when it is a JSON string and nil otherwise (#769).
Claude's text block and each Gemini and OpenAI text part are read through it.
Before, a text that was an object, a list or a number did not raise: the
callers turn the text into a string first, so `#parse_json_object` already
raised `ProviderError::InvalidResponseError` for it. Prose callers did not
fail, though. `#text_or_raise` returned the Ruby form of the value, such as
`{"a" => 1}`, and the duck or a follow-up showed it as the reply, while Gemini
and OpenAI joined a number or a list into the text beside the real parts. Now
Claude reads no text from such a block, so the caller raises
`InvalidResponseError` as for a reply with no text.

## `#joined_text`

Gemini and OpenAI send a reply's text as a list of parts. `#joined_text`
joins the text of the parts each provider picked as text, and returns nil when
any one of them is not a string, so the caller raises `InvalidResponseError`
as it does for Claude. Keeping the other parts would hand the caller a reply
with a piece missing from the middle, which reads as whole and is not. A list
with no text parts still joins to empty text. Elements that are not objects
are dropped earlier, by `#object_list`, and a part of another type is never
read, so neither makes the reply unreadable.

## `#log_raw_snippet`

Raw output is logged instead of put in an exception message, which would reach
flash alerts and error trackers. `.scrub` repairs a multi-byte character that
`byteslice` cut in half.

## `#log_usage`

Rescues database errors only. Swallowing anything else would silently empty the
table that cost questions rely on.

It checks out no connection by hand. `ApiUsage.create!` takes one through
Active Record's `with_connection` and returns it after the write, on any
thread, and a fan-out thread also runs inside the executor
(`docs/code-notes/app/clients/caller_zone_thread.md`). The block that wrapped
the write in `connection_pool.with_connection` came out with #754; a failed
checkout still raises `ActiveRecord::ConnectionTimeoutError`, which the rescue
logs.

The row's `cost_usd` is priced here, at call time, from the subclass's
`PRICE_PER_MILLION`, so a later price change never rewrites an old row. A model
with no price writes a null cost and a warning instead of raising, because the
call the row records has already happened. A provider whose `prices_usage?` is
false, every provider but Claude for now, writes a null cost and no warning,
since the gap is deliberate.

## `#output_count_text`

A cut-off reply's error reports how many output tokens it used. When the
reply's usage block could not be read, `UsageCounts` marks its counts unknown
(`tokens_unknown`) and the count in the result is a fallback 0, so the message
says the count is unknown instead of reporting 0 (#773). A timeout never
reaches this message: it raises `TimeoutError` from `#call` first.

## `.cost_usd`

On a priced provider, a result with no tokens of any kind costs zero whatever
its model, so a call that failed before a reply is never left unknown. A
timeout is the exception: `failed_call_result` carries `tokens_unknown` from
`ProviderError.leaves_tokens_unknown?`, and the cost stays null with no warning,
since a gap the error explains is not a missing price. A reply whose token
counts could not be read carries the same mark from `UsageCounts#mark`, which
logs its own warning (`docs/code-notes/app/clients/usage_counts.md`). `Price`
turns each rate into a `BigDecimal` through `to_s` when the table is built, so
`0.2` stays two tenths rather than a float's nearest value, and a missing or
negative rate raises at boot rather than on a call.

## `#build_review_section_prompt`

It gathers values only: the section, `DailyResponse#answer_for`, `DailyResponse#answered?` and the rung from `#review_rung`. `ReviewPrompt.for_section` chooses between the graded and the walkthrough prompt (#583). It is the one reader of `ReviewApproachParagraph.enabled?` and `ReviewMissReason.enabled?`, which it hands over as `approach:` and `why:`, so the prompt class never reads the environment. Every mode of `script/model_comparison.rb` that grades a section (`review`, `review_calibration` and `review_stability`, which the regrade script runs) builds its prompts through this method, so they follow the switch too. The `review_prose` modes call only the prose judge. Unset both variables in the shell to compare today's prompt.

## Explicit model operations

An explicit operation starts with an orchestration service that has no
transport. Fan-out creates its own clients through the operation's
captured bindings. Drafting and judging preflight the required routes
before generation. Optional prose grading runs only with the approved
Claude model and controls. An unusable optional judge leaves the original
grader feedback.

Explicit operations use the sensitive transport boundary, including for
providers that echo a private model ID in an error. Invalid JSON logs
omit response excerpts. Model IDs are stored in owned usage and
provenance records.

`call_and_read` keeps provider and purpose attribution through reply
decoding and validation. A malformed reply keeps the usage recorded by
the dispatched call and does not trigger another request.
