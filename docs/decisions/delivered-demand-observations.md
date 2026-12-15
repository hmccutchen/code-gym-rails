# Delivered demand observations

The first delivered-demand observation uses the existing ordinary single-snippet Code Review judge. The captured application, test-file or schema-review plan explicitly opts into that contract. The section-kind registry owns eligibility, with no demand support by default. Code Review permits source-backed and generated application snippets under its own mode and artifact checks. Application Code, Test File and Schema Review can share the same snippet shape. The captured plan mode authorizes the observation and is stated in the judge request. Direct judge callers default to opting out. It compares the reasoning required by the public task with the captured kind-level definition and returns matches, below, above or uncertain. The observation is descriptive and changes neither generation acceptance nor learner progression.

The optional result requires a bounded explanation and, except for uncertainty, one exact unique quote from exactly one kind-owned public citation field. A quote shared by fields is ambiguous. The prompt and validator share one set of text bounds. Missing or malformed evidence contributes no observation and never invalidates an otherwise valid ordinary verdict. A server envelope binds the result to its version, captured review mode, requested rung, actual definition text and a digest of the public task. Legacy version 1 records application mode; version 2 requires the separate captured-mode identity described below. The kind’s `judge_visible` projection is the one source for both prompt content and artifact identity. It strips private keys, server stamps and kind-hidden fields. A quote proves where the explanation refers; it does not mechanically establish the correctness of the model's difficulty judgment.

Only a kept, unedited final artifact receives an observation. Rejected, dropped, edited, provider-fallback and unsupported artifacts contribute no claim. No extra provider call or retry is added. Fresh generation replaces the private plan notes; additions merge only their own kind's observation while retaining other kinds. The sidecar lives under `plan_notes.demand_judgments`, outside exercise content and the practice-schedule envelope.

Progress reads observations only for the learner's own answered, assessed work and rechecks their envelope against the frozen task and saved requested rung. Older tasks and invalidated evidence simply have no observation. The existing Recent exercise levels disclosure shows the verified status and bounded explanation, with its cited public task text when present. Uncertain observations show their explanation without a citation. Rails escapes the explanation and quoted text. These details appear only for the owner’s submitted, answered and assessed work; an invalid or stale envelope supplies no details. No historical backfill occurs.

Coverage includes single-snippet Application Code, Test File and Schema Review, ordinary Plan Review, Coding Challenge and corroborated Design Comparison, including supported source languages. Multi-file Code Review, Bug Hunt, Authentic PR Review, finding-specific judging, immediate practice, other unsupported exercise kinds and edited tasks remain unverified by this contract. A later contract can add coverage while preserving explicit uncertainty. This milestone does not change mastery, retention, held-rung evidence, difficulty-suggestion eligibility or promotion thresholds; suggestion explanations include descriptive observation counts.

Simpler or Guided work does not become normal-demand merely because a judgment matches the requested definition. Existing `SectionDemand` and assistance readers keep their own authority. An observation can be inaccurate despite grounded citations, and must not serve as an automatic promotion gate.

## Descriptive advancement policy — owner approved 2026-12-15

Verified demand observations describe exercise difficulty. They must not become
an eligibility requirement for upward difficulty offers. No observation may
independently authorize, suppress, delay or invalidate an offer, including when
Apply revalidates it. Coding Gym offers opportunities to attempt harder work;
these offers do not certify professional competence.

| Observation | Interpretation |
|---|---|
| Matches requested level | Corroborating evidence of appropriate exercise difficulty. |
| Above requested level | Additional encouraging context. |
| Below requested level | A potential exercise calibration problem, with no inference of learner deficiency. |
| Uncertain | Inconclusive evidence. |
| Missing or unsupported | No positive or negative inference. |

A favourable observation cannot compensate for missing required advancement
evidence. An unfavourable, uncertain or absent observation cannot prevent an
otherwise eligible offer. Unsupported formats and historical work without
observations retain their ordinary eligibility and evidence-window positions.

Existing performance thresholds and the five-result window, favourable breadth
across two valid concept identities, recorded-assistance corroboration,
assessment-objection handling and Apply revalidation remain unchanged. Unknown
assistance cannot supply the required no-recorded-help result; unknown demand
has no eligibility consequence. `SectionDemand` still owns normal-demand
eligibility from the delivered support and easing stamps, independently of
`DemandJudgment`. A matching observation cannot turn Guided or eased work into
normal-demand work.

Learner acceptance, manual difficulty choices, locks and dismissal behavior
remain unchanged. This policy changes no historical grade, mastery receipt,
retention interval or accepted difficulty change. Observations remain inspectable
on existing Progress surfaces, with no added calls, coverage or scoring.

Future reconsideration requires comparable coverage across core formats,
independently supported judge calibration and a way for learners to challenge
questionable observations. These are considerations for a separate future
decision, not requirements to implement or an authorization for a gate.

## Captured review modes

New observations use version 2. The judge receives the server-captured review mode and the mode-aware level definition. A private per-kind `plan_notes.demand_modes` capture accompanies each observation. The reader requires that independent capture to reconstruct and validate the envelope. Missing, malformed or mismatched capture leaves the observation unverified. Provider replies cannot choose their own mode.

Version 1 application observations remain readable without a new mode capture. A version 1 envelope paired with a new capture is rejected, so changing a new envelope's version cannot bypass its binding. No historical records are backfilled. Add replaces only its generated kind's observation and mode capture together; regeneration replaces both with the new final artifact's evidence. Existing application opt-in callers retain their version 1 contract when no explicit mode is supplied.

Mode coverage remains descriptive. The new formats add no calls, retries, grading effects or advancement requirements.

## Ordinary Plan Review

Ordinary Plan Review participates through the same existing judge call and
version 2 envelope. Its registry capability supplies the captured `plan_review`
mode and public citation fields (`plan_excerpt`, `scenario`, `question`). Code
Review retains its own captured review mode and citation fields. Shared generation
asks each kind for this context and stores each kind’s independent mode capture.

The judge sees the public plan and requested Plan Review level definition.
Planted flaws and pushback keys remain stripped by the shared `judge_visible`
projection. A uniquely cited public plan span can ground an observation; a hidden
key citation cannot. Finding-specific and immediate judges, edits, dropped tasks
and provider fallbacks contribute no observation. Progress uses its existing
owned, submitted, answered and assessed readers and rejects a missing or changed
mode capture. These observations remain descriptive and do not change promotion.

Legacy Code Review version 1 and captured Code Review version 2 records keep their
existing readers. Plan Review requires its own captured version 2 mode and cannot
be introduced through the legacy application fallback. Local prose fixtures and
fake-provider call accounting establish contract coverage, with no billed calls
or claim of calibrated judgment accuracy.

## Ordinary Coding Challenge

Coding Challenge supplies its captured `challenge` mode through the registry.
The public requirements in `question` must be nonblank. Starter code is optional;
a missing or empty starter does not prevent an observation when the question
states the implementation task. Public citations can refer to `question`,
`scenario` or `starter_code`, with the existing unique-citation rule.

The existing ordinary judge receives the public implementation task and the
requested Challenge level definition. The shared projection strips answer keys.
Version 2 observations bind to the final task and separately captured mode;
legacy application observations cannot authorize Challenge evidence. Kept,
unedited tasks alone receive observations. Add preserves other kinds while
replacing or clearing its generated kind's observation and capture together.
Progress reuses its existing ownership and assessed-answer checks.

Representative local requirement and starter fixtures, a fake-provider call count,
and mixed-kind pipeline cases verify this contract. They do not calibrate the
model's difficulty judgments. Generation, grading and advancement retain their
existing behavior, including finding/immediate and provider-fallback exclusions.

## Ordinary Design Comparison

Design Comparison supplies captured `design_comparison` mode and public citation
fields `scenario`, `question`, `piece_a` and `piece_b` through the registry. Its
question and both arranged pieces must be nonblank strings. Canonical authoring
names never qualify an unarranged draft. The judge receives the public A/B task
with the existing requested tradeoff definition and independently returns its
choice through the existing private `better` field. Hidden deciding facts,
principles and costs remain in the answer key.

Only an unchanged keep with a blind choice agreeing with the stored key can
contribute a demand observation. Missing corroboration, solve disagreement,
rejection and fallback produce none. The ordinary acceptance and retry policy
for solve disagreement remains unchanged, including at principal level. Edit
checks retain their current acceptance and solve receipts but cannot contribute
observations in this slice. A restored original also has no observation because
its original verdict requested an edit rather than judging it unchanged.

Captured version 2 binds the observation to the final public A/B artifact and
its requested definition. Legacy application evidence cannot authorize this
kind. Add replaces or clears its generated kind's observation and mode together
while preserving sibling evidence. Regeneration replaces the complete observation
and mode maps with the new set's evidence. Reviewed Progress uses the existing
ownership, submitted-answer and assessment checks.

Equivalent-behavior pricing-policy fixtures exercise a stated change constraint,
with fake-provider call accounting and unchanged solve-chain checks. This is
contract coverage rather than calibrated judgment accuracy. No new calls,
schemas, promotion rules or grading changes are introduced.
