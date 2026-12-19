# Two-stage generation

the weekday batch drafts a set, then reads each
section back and decides keep, edit or reject
(`AiService#generate_judged_exercise`, which delegates everything after the
draft to `JudgedGeneration`). It exists because two real sections
shipped broken in the same way. A `code_review` planted on a Ruby `Thread`
needed the engineer to know how threads behave, and a game-flavored one
needed to know that render loops are hardware-dependent. In both the missing
knowledge was not the tagged concept, so `ConceptReference` — which explains
only the tagged concept — had nothing to offer, and the section was
unanswerable for a reason no downstream check could see.

**Every weekday generation, regeneration included.** Judging costs a
second provider call per section and a possible third for a retry.
`GenerateDailyExercisesJob#generate_for(user, judge:)` passes `judge: true`
from the cron branch and, on a weekday, from the on-demand branch too. It
was cron-only at first, but a user who opened the dashboard before their
8am tick got an on-demand set, and the batch then found the day filled, so
an early riser was rarely judged. The cost of the change is a longer
spinner on the dashboard, which is why `dashboard/_generating` polls for
`CallProfiles::JUDGED_GENERATION_BUDGET` rather than the draft's budget alone.
A weekend "generate anyway" set is judged too (2026-11-05): its
`code_review` was then always a `bug_hunt`, which never ships unjudged
(`docs/decisions/bug-hunt.md`; that weekend rule was retired on 2026-12-09). Before that, weekends took the single-stage
path and `AiService.judged_on?` named the judged days; with every day judged,
the predicate went, and then the single-stage path itself (#703).

**Regeneration is judged, under a deadline.**
`RegenerateExerciseJob` calls `#generate_judged_exercise` on every day, as
first generation does.
Regeneration is the way to get a saved pair of daily kinds into today, so it
should not ship sections first generation would have rejected. A judged day
can take `JUDGED_GENERATION_BUDGET`, 2,357 s, and a claim window that long
would let a crashed worker block `/regenerate` for 39 minutes. So the job
runs under a `GenerationDeadline` measured from the claim, not from job
start, so a slow pickup comes out of the same budget.

- **The deadline** is `DailyExercise::REGENERATION_DEADLINE`: one worst-case
  draft plus one worst-case judge plus `JOB_PICKUP_MARGIN`, 946 + 181 + 60 =
  1,187 s, about 20 minutes. When the job starts within the pickup margin,
  that is room for one draft and one judge even if both run to their worst
  case. A slower pickup, or a draft that runs long, can leave too little for
  the public judge. Ordinary fallback rules still apply. A section requiring
  a private check drops if less than 55 seconds remain for that check. `REGENERATION_STALE_AFTER` adds
  `WRITE_MARGIN` (60 s) for the work after the last call, 1,247 s in all, up
  from 1,006 s.
- **The rule.** `AiService#call_and_log` takes the deadline and checks it
  first, before any request is sent: the
  call's own worst case (`AiService::Request#worst_case_seconds`, retries
  included) must still end in time, or it raises `ProviderError::DeadlineError`,
  a `TimeoutError`. The worst case comes from the request itself, so a
  request with a shorter read reserves only that. It shares
  one formula with `CallProfiles.worst_case_seconds_for`, which the constants
  above use. Checking the worst case rather than the clock alone makes the
  deadline a ceiling on the job: a call begun just before it can't overrun.
- **What a stop costs.** Because the check sits in `call_and_log`, it runs
  after the plan, history, ladders and prompt are built, since that
  preparation spends time too. A draft that no longer fits ends the run
  before any request, releases the claim and leaves today's set, shown as a
  timeout. `#judged_generation_provider(deadline)` passes the deadline to
  `#judge_section` and `#retry_section`. A judge that can't start is a
  fallback that keeps the draft (reason `deadline`, kept apart from `timeout`
  so queue delay doesn't read as a slow judge). A retry reserves its re-judge
  too: it starts only when its own worst case plus a judge's still fits,
  through `GenerationDeadline#leaving`. A retry that can't start returns nil
  and drops that section. The reservation can still come up short, since
  logging the retry's usage and ingesting it (formatting its code included)
  run between the two calls. So when the deadline stops a retry's re-judge,
  `JudgedGeneration#rejudge` drops the section rather than keep it: a retry
  replaces a section the judge already rejected, and shipping it unchecked
  would undo that rejection. No further retry starts. Any other re-judge
  fallback still keeps the retry, as before: a provider failure on the
  judge is rare and says nothing about the section, while a deadline stop
  is the expected result of a slow run. The draft reserves only itself, since a
  draft whose judge can't start still ships. The sections already kept land,
  since throwing away a judged day over one late retry costs more than one
  dropped section. If nothing is left, `AllSectionsRejectedError` keeps
  today's set, and the job says the new set failed its quality check.
- **What it costs.** A weekday regeneration makes one draft call plus one
  judge call per section (two to four), and up to two retries and re-judges
  per rejected daily kind or one per rotated kind, all within the deadline.
  It used to make one call.

**The judge classifies; it never writes a second draft.**
`SectionJudgePrompt::SYSTEM` states the principle it turns on: "A question may be
difficult, unfamiliar, or conceptually demanding. Its difficulty must come
from the intended reasoning task, not from unclear wording, missing
information, or accidental prerequisites … Never reject a problem for being
hard." It may rewrite prose fields and nothing else — never code, schema,
options, blocks, the tagged concept, the kind, or any field carrying the
planted defect — and it is told not to change the task or the pitch. A
creative second pass would be a second generator, with a second set of
failures nothing checks.

**Each kind states its own task**, so the judge measures a giveaway against
something concrete rather than a general idea of fairness:
`ExerciseSection.judge_task` is the one-sentence task (abstract on the base
class, so a new kind fails loudly rather than shipping unjudged),
`.discovery?` marks the kinds whose task is to find something hidden
(`code_review`, `design_comparison`, `security_review`, `plan_review`,
`parsons_problem`), and
`.prose_fields` bounds what may be rewritten. A kind whose task is to name
the concept is not rejected for naming it: the prompt says so outright, and
"What vulnerability exists in this endpoint?" is the intended framing for a
security review.

**Every deterministic check lives at the boundary, in `JudgeVerdict`.**
`STATUSES`, `ISSUE_TYPES` and `PRINCIPLES` are closed lists;
`.parse` refuses a status, issue type or principle outside them, a rewritten
field that is not one of the kind's `prose_fields`, a field rewritten to
blank, and evidence or a rejection reason that is missing, blank or not a
string. Evidence is not matched against the section's text: nothing acts on
it, and a verdict refused over a paraphrased or elided quote falls back to
the draft, so a real rejection would ship the broken section it caught. It
is there for a person reading the log. `#apply` merges the rewrite
over the section, leaving the artifact untouched. Because the code checks
all of that, the prompt states only the semantic judgments — the same split
`ProblemSetIngest` applies to a problem set.

**Concept history is deliberately not passed.** The judge sees one section,
its concept, its rung and lock state, and the kind's task; no other section,
no rationale, no history. That severs the channels a tier could leak
through, and it costs something real: the judge cannot know what this user
has met, so "unstated prerequisite" is judged against the rung's
`KindDifficulty::LEVEL_DEFINITIONS` sentence rather than against the person.
The app records nothing about incidental knowledge anyway — whether someone
knows what a Thread is was never tracked — so there is no history that would
have answered it.

**A rejection buys a bounded number of retries, never an open-ended
loop.** The count is a plan fact, `DailyPlan::Result#judge_retries`: 2
(`DailyPlan::DAILY_JUDGE_RETRIES`) for one of the plan's daily kinds, since
every day is built around them, and 1 (`ROTATED_JUDGE_RETRIES`) for every
other kind. It was a kind facet until the daily kinds became a per-user
value (`docs/decisions/daily-kinds.md`). `retry_section` regenerates
that kind alone through the same renderer and the same ingest —
`GenerationPrompt#render`'s `only:` restricts the kinds and the schema,
`fixed_concept:` adds the line naming the concept the section must carry,
and `ProblemSetIngest`'s `fixed_concepts:` enforces it through
`enforce_fixed_concepts!` at the boundary. The concept is fixed because the
plan placed it: a retry free to choose again could drop a due retention
check. Each retry is judged again. Rejecting the last retry drops the
section. A retry whose section fails its kind's boundary check
(`.reject_unusable!`), such as a code review snippet past its line cap,
leaves ingest no usable section; ingest raises
`ProviderError::UnusableSectionError`, logged as `[judge_retry_unusable]`,
and that retry is spent and the next one starts if any are left (#605). A
retry generation that fails for any other reason (`[judge_retry_failed]`)
drops the section at once: a rate limit, a bad key, the deadline, invalid
JSON, a reply that leaves the section out, or one tagged with a concept
other than the fixed one. The owner chose to keep the last two with the
drops. `enforce_fixed_concepts!` runs before formatting and the boundary
checks, so a reply with both a wrong concept and an unusable section is
refused for its concept and drops too. The outcome's `retries` counts judged retries, and
`retry_principle`, `retry_issues`, `retry_evidence` and `retry_reason`
are lists with one entry per judged retry, in order, so a judge solve's
`attempt` never skips a number. `unusable_retries`, present only when a
retry was refused, counts the refused ones.

**A retry is told why its section was turned down only when the cause is
recorded** (#610). The cause is a code: the judge's `principle`, or the
`<kind>.<check>` code a kind's `.reject_unusable!` raises with
(`ExerciseSection.refusal_codes`, carried on `UnusableSectionError#code` and
`ProblemSetIngest::Unusable#code`). The first retry gets the draft's cause,
and each later one the cause that turned down the retry before it.
`GenerationPrompt::RetryReasons` maps each code to one fixed plain-language
line; with no recorded cause, or one missing from the table, the prompt
names no reason and only asks for a new section for the same concept. The
prompt never carries the rejected draft or the judge's own `reason` and
`evidence`, which are model-written and can quote the draft. A spec holds
the table to exactly the judge principles and the kinds' refusal codes, and
each line has its own snapshot. A provider failure on a retry still drops
the section, so no cause is passed for it.

**A drop removes the key after ingest**, so no placeholder exists and every
downstream count still derives from `active_section_keys`. The dropped keys
persist on `daily_exercises.dropped_sections` (jsonb), and the dashboard
says so in one muted line (`dashboard.section_left_out`), which is the only
user-facing change. Every kind can be dropped, both daily kinds included:
with two of them, a day without one is still a day. A day whose sections
are all dropped raises `ProviderError::AllSectionsRejectedError`, which
`GenerateDailyExercisesJob` records through `persist_failure` like any
other failed generation, so no empty day is ever written. Before both
fixed kinds existed, a twice-rejected `code_review` shipped with
`fallback: anchor` and an `anchored: true` stamp. Older rows keep it, and
nothing writes or reads it, so it is no longer a server stamp.

**The rotation trade is stated rather than compensated for.** A dropped
section still reads as scheduled: `User#recent_exercise_history` puts the
dropped keys back into `section_keys`, so the retired `SectionRotation` saw the kind as
shown and its staleness does not grow from a delivery failure.
Workload now gives drops no completion credit. Its unified fold reads real
active core volume, assigned base count and qualified completion. A full
short day supplies no capacity proof and is not a user skip; a skipped
remaining core section is still an actual skip (`competency-gate.md`).
This replaces the old mean/stretch rule and its capped drop credit.
The cost of the rotation trade is the reverse
of the loop it prevents: a kind the judge keeps rejecting can go unseen for
a long time without the starvation guarantee noticing. Nothing in the
rotation compensates, on purpose. (The coverage exception that once added
such a kind back on a two-section Automatic day was retired in #862.) Drop rate per kind is read off the
`[difficulty_diagnostics]` line's `judge:` entries, which are keyed by
section key and carry `dropped: true`; rejection rate per principle comes
off `principle` and the `retry_principle` list in the same entries, each
with the `evidence` the judge quoted and the `reason` it gave, so a rate
can be read back against the text it was about. A design comparison's
entries carry no evidence or reason, for the reason `design-comparison-the-second-fixed-section.md` gives. That drop rate is
the thing to watch, and `pattern` is the likely candidate, since its task is
the least stated in the generation prompt.

**Planned concepts a drop left unhosted are recorded and nothing is
rescheduled.** The plan attributes a concept to a section only in the fourth
slot, so `unhosted_concepts` decides after the fact the way `GenerationDiagnostics`' retention log
already decides honored: the dropped section's own concept, matched against
what the plan offered as a due check or as reinforcement. It can therefore
never name a concept the plan did not offer. The `[retention]` line gains
`dropped=key:concept`, so a due check tagged on a dropped section reads as
offered rather than honored, and the diagnostics payload gains `unhosted:`.
Each of the two `[retention]` lines names only its own track's drops: a
dropped fourth-slot kind (`ExerciseSection.fourths`) goes on the fourth
bucket's line, and every other dropped kind on the language line.

**A judge failure never costs the day its set.** When `judge_section`
raises, times out, or returns output `JudgeVerdict` refuses, the draft
section stands unedited, `fallback` records the reason from
`AiService.judge_fallback_reason` (`invalid_output`, `truncated`,
`invalid_json`, `refusal`, `timeout`, `deadline` when a regeneration's
deadline left no time to start the call, the shared error code, or
`http_<status>` when the provider refused the request itself), and
`[judge_fallback]` warns. The warning adds the error's message only for a
refused verdict (`JudgeVerdict::Invalid`), never for a provider error, whose
body can echo the section. An `Invalid` message never depends on the
submitted `better`, but it can echo a short value the judge wrote (an
unknown status, issue type, principle or field name), so it is cut to
`JudgedGeneration::REFUSAL_DETAIL_LIMIT` characters; that echo is the
remaining risk. The one exception is a retry's re-judge stopped by
the deadline, which drops the section (see the regeneration deadline above).
Provider errors carry the response's HTTP status
(`ProviderError#http_status`); authentication and rate-limit errors keep
their own codes. The judge is never retried. The review prose
judge reads the same table, so the two judges' fallback rates compare.

**The judge's reply is held to a schema on Claude.** Its call is capped, so
it runs with thinking off, and with nowhere else to reason the model once
wrote its checks out as prose and never reached the JSON. `judge_section`
passes `JudgeVerdict.schema_for(kind)` as `response_schema:`, and
`ClaudeService` sends it as structured output (`output_config.format`), so
the API only lets the model return one of the three verdict shapes. A
prefilled `{` was the other option; every model `ClaudeService` routes to
rejects a prefill with a 400. The schema is built from the same closed
lists `.parse` checks, and `.parse` stays the boundary, since the schema
cannot bound string length. `GeminiService` sends the same schema as the
Interactions API's `response_format` (`type: "text"`, `mime_type:
"application/json"`) (#228). Gemini documents only part of JSON Schema, and
the verdict schemas use `anyOf`, `const` and `additionalProperties: false`;
a schema Gemini refuses fails the call, which falls back to the draft like
any judge failure. `script/check_gemini_structured_output.rb` sends judge
fixtures on the production route to confirm Gemini accepts them.
`OpenaiService` answers a request's `response_schema` with JSON mode (`text.format:
json_object`) rather than the schema: OpenAI's strict schemas need an object
at the root and every property required, and `VerdictSchema` builds an
`anyOf` with optional fields. JSON mode guarantees a parseable reply, and
`.parse` holds the shape. OpenAI refuses JSON mode with a 400 unless an
input message mentions JSON, and the system prompt goes in `instructions`,
which it does not check, so `OpenaiService` ends the input with
`JSON_MODE_REQUEST`. Before that, only a section whose own text happened to
mention JSON was judged on OpenAI (#253). JSON mode alone left the model to
learn the reply's shape from the prompt text, which never lists the design
comparison's `better` field among its reply shapes, so `JSON_MODE_REQUEST`
now reads "Reply with a JSON object matching this JSON Schema:" and the
request's schema follows it as compact JSON. Strict mode stays off for the
`anyOf` reason above, so `.parse` is still what holds the shape
(`docs/answer-key-trust-spec-2026-10-22.md`, "Judge failures").
`response_schema:` and `single_attempt:` began as optional keywords on
`#call`, added one at a time like `cache_system:`, `max_tokens:` and
`history:` before them. They are now fields of `AiService::Request`.
`judge_section` and `judge_review_prose` (`ReviewProseVerdict.schema`) pass
a schema to `AiService.request_for` per call, and every other caller leaves
it nil; the `judge_review` row of `CallProfiles::BY_PURPOSE` sets
`single_attempt`, and no other profile does. The additive-keyword pattern
was replaced because each new keyword meant editing five `app/` files and
every spec that overrode `#call`, while the settings are facts about a purpose.
`spec/clients/provider_request_characterization_spec.rb` records the body
each purpose's request sends to each provider and fails on any changed
byte, which holds every caller that passes no schema byte-identical.

**Known leak, reported and left.** The reference disclosure above a section
is titled "Reference — <concept>: how it works", which on a discovery kind
names what to find before the engineer looks. It is the same leak the judge
is told never to flag, because the label already exists outside the section.
Fixing it means a neutral summary until the section is answered, which is a
change to the reference, not to generation.

**Cost and latency are estimates.** Against an Opus 5.5 draft and a Sonnet 5
judge on a four-section day, the draft is roughly $0.15-0.23; judging adds
about $0.03, and one retry with its re-judge about $0.07 more — under a
fifth of a normal day, and Haiku would halve the judge's share. Worst case
runs about 55-155 seconds on top of the draft for one retry cycle (judge
fan-out 5-15s, retry 15-40s, re-judge 5-10s), plus about 20-50 seconds and
$0.07 when a daily kind needs its second retry, and stays there however
many sections were rejected: the retries fan out the same way the judging
does, so the day waits for the slowest rather than their sum.
`JUDGED_GENERATION_BUDGET`, which the dashboard's generating poll reads,
derives its retry cycles from the larger of the two retry counts, each
cycle `worst_case_call_seconds(RETRY_READ_TIMEOUT)` plus
`worst_case_call_seconds(READ_TIMEOUT)`, plus one judge call when a kind
re-judges its edits. Each retry asks for one
section, so it runs on `RETRY_READ_TIMEOUT` rather than the draft's
300-second budget. Both figures assume that token
shape and that list price; re-measure against `ApiUsage` rows under
`purpose: "judge_section"` rather than re-deriving them.

**Stage 1 never carried `PLAIN_LANGUAGE_STANDARD`.** The standard is
interpolated into the duck, alternates, follow-up, grading, concept
reference and recognition guide prompts, and into neither `build_system_prompt` nor
`GenerationPrompt#render`. `SectionJudgePrompt::SYSTEM` does carry it, which is the
point: the judge rewrites prose, so the standard sits where the rewriting
happens. So nothing was removed from the draft prompt to
make room for the judge: the field bounds it does carry define the artifact
or are enforced by ingest, and they stay. Prose quality is the judge's job
by assignment, not by subtraction.

**The judge is shown the section, not how it was made.** `SectionJudgePrompt.generate`
strips the answer key and every `ProblemSetIngest::SERVER_STAMPS` field, so
it never learns the day eased this section, which real file grounded it, or
that an earlier verdict rejected it. It also strips the kind's
`.judge_hidden_fields`: a multi-file code review's file fields, which it
shows instead as numbered files after the JSON (`.judge_attachment`), so
the judge reads the changed line numbers the page marks rather than the
provider's quotes (`docs/decisions/multi-file-code-review.md`, #625, #630). `current_schema` is deliberately not
stripped: it is on the engineer's screen, and answerability depends on it.
The rung and lock state reach the judge as stated arguments instead, since
a level is what it measures against. `SectionJudgePrompt::SYSTEM` enumerates the
rejection principles and issue types from `JudgeVerdict`'s own constants
rather than restating them, so the prompt cannot offer a verdict the
boundary would refuse.

## Coding Challenge behavior checks (CG-06.1)

A Challenge should tell the learner what callers can observe and leave room
for different implementations. State an edge case when it changes which
answers work. For example, rounding tax per line and rounding the invoice
total give different answers for two six-cent lines taxed at ten percent.
A requirement to match accounting needs to say which rule accounting uses.
A simple list operation needs no policy for inputs outside its stated domain.

The ordinary judge traces the question, scenario and optional starter
together. A missing rule that changes correctness and cannot be inferred
is `underdetermined`. Mutually exclusive requirements that make a solution
impossible are a `reasoning_failure`. A prose edit may clarify an implied
fact. Inventing a policy would change the exercise.

Use the existing level definition to assess the work. Concurrent retries
competing for the last ticket require reasoning about two guarantees at
once. Describing a distributed platform around a local sort adds no such
work. A level mismatch alone remains descriptive under the
[delivered demand decision](delivered-demand-observations.md).

The Challenge kind supplies generation guidance on drafts and retries and
judge guidance on ordinary sections. Finding judgments keep their own
criterion. The existing retry receives only the fixed cause line. The
`challenge_*.json` judge fixtures record expected outcomes for comparison.
Prompt specs check what the model sees. Measuring its decisions requires
a separate model run.

## Private reference check (CG-06.2)

The owner authorized one additional paid Judging request per eligible exercise.
The public judge has to sketch a design or discover plan flaws independently.
Giving it a reference, even at the end of the same prompt, would disclose the
answer before it solves. Its verdict and demand assessment remain public-input
only.

After public judgment, edits and ordinary retries, check each surviving System
Design or Plan Review section with a stored reference once. Immediate finding
tasks have no reference. A missing optional Plan Review key needs no check.
The sensitive request pairs the final public task with its own cleaned key,
excluding Guided choice answers. Check material contradictions, consequences
and failures against stated constraints. The design remains illustrative.
Plan Review grading still works from the public task.

Only a keep permits delivery. Reject, invalid output or transient failure drops
that section. Existing fatal route errors still abort. This check cannot edit,
supply a retry reason, start a creative second pass or contribute demand or
grading evidence. Record usage under judge_section and keep raw content out of
logs. Ordinary cause-only retries and public fallback rules stay in force.

Checks run concurrently across sections, without transport retries. The
first-set concurrency and stale-claim windows account for one extra call in
the longest chain. Existing hard deadlines still cap Add and regeneration.
The offline guided steps measurement retains its public-judge-only budget.
