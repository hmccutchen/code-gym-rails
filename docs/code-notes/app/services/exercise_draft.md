# `ExerciseDraft`

Moved out of `AiService` (#431). It drafts a day's set and retries one
section, reaching the provider only through `ExerciseDraft::Provider`, so its
specs drive it with lambdas. The draft carries its user and language, so a
retry needs only the draft, the kind and the concept.

The `generate` callable accepts an optional block and returns its result,
or the parsed hash when no block is supplied. Ordinary drafting, section
retry and immediate practice supply their ingest work as that block.
`AiService` runs it after JSON parsing while dispatched reply metadata is
available, so terminal ingest refusals log once without changing their
exception, code, usage row or retry policy. Recovered section refusals retain
the existing `[unusable_section]` diagnostics. Script adapters forward the
block and tally raw parsed output before invoking it.

When the call uses `AiService`, the draft also carries the observed model
identifier for solve records. It never becomes part of a provider prompt.

## `.call`

Jobs supply a frozen `PracticeGeneration` context. Planning uses a fresh
user with the captured settings assigned in memory; no profile is saved.
The draft carries that same context, actual rungs and resolved practice
adjustments through retries and the final judged result. The method-length
exemption keeps this capture/plan/call/ingest sequence together; policy
decisions remain in the named model and prompt collaborators.

The captured date fixes weekday mode, workload cutoff and the eventual stored
date. Initial delivered-history, due/overdue checks, inactive coverage and
featured selection remain live reads; this is not a historical snapshot of
every planning input.

`LanguagePrompts.for` runs first. Planning reads `ConceptVocabulary`, which
raises its own unknown-language error, so checking first makes an unsupported
language fail as `SetupError` before any planning work.
`ConceptVocabulary::UnknownLanguage` is a `SetupError` too, so the check
changes when the failure happens, not how it's classified.

Before planning it asks `FeaturedConcept.for(user)`, which can store the
week's pick, and passes its concept name to `DailyPlan.for(featured_concept:)`.
A database error from that lookup is logged and planning goes on with no
featured concept, since a missing exclusion costs one hidden-kind callout
mismatch the guards already cover, and a failed lookup should not stop the
day's set. The plan carries
it to the prompt, the ladders, the host checks and a retry, so all of them see
the same concept, and generation leaves it out of the sections that hide their
concept (#687). The lookup is here, in the service, so the pure plan reads no
table.

Assessed performance and delivered-content history are each fetched once.
The draft captures both whole projections and retries reuse them.
It also captures every kind's effective rung once, before the call, using
the captured difficulty, and retains the profile's baseline level. Initial
and retry prompts, ingest, ladders, the judge and requested diagnostics reuse
these captured values; judged notes persist the map as the period's input snapshot.
The map and its level strings are frozen independently of the user's fields.
Diagnostics log only assessed performance under `recent_performance`;
delivered scenarios are not added to logs.

## `.retry_section`

A retry renders from the draft's own plan, history and difficulty with fresh
ladders for the retried kind, and stores nothing on the draft. It passes the
deadline less a judge's worst case, so its re-judge still has room.

## `.finish`

`draft` still holds every drafted section, so `GenerationDiagnostics#finished`
can name a dropped key with its concept. The logging itself, and its notes,
are in `docs/code-notes/app/services/generation_diagnostics.md`.

## `.record_suggested_concepts`

Rescued per suggestion, so one bad name can't discard the rest, and a failure
here never breaks generation. Each write goes through the provider's
`record_suggestion` callable, which is `AiService#record_suggested_concept`,
so a script's service subclass can override that method to keep a comparison
run from writing `SuggestedConcept` rows (`script/model_comparison.rb`,
`script/concept_reference_calibration.rb`).

## Key notes on a retry

`.retry_section` returns only the retried section, so it logs the ingest
result's key notes itself before returning. Otherwise a retried keyed
section would go missing from the `[planted_key]` lines the quote threshold
is counted from.

When the captured plan selects an accepted finding, the draft carries its
validated judgment through the first generation, any retry and the blind judge.
The source is checked again before dispatch. An ineligible source leaves the
planned exercise to ordinary generation and judging.

## Immediate practice

An explicit Practice now request builds one short application from the owner's
validated source. The original exercise's language must fit the current
preference. The draft and retry use the kind's current rung and lock. Their
deadlines reserve time for an independent judgment on the final ingested text.
The judge compares the original artifact with exactly the fields the learner
will see. One rejected draft can receive one retry.

The short prompt takes its criterion from the source and has no daily
performance or delivered-content inputs. Its compact section retains the
public fields, concept and server-stamped rung. The caller receives the
ordinary judged target and credential identities for its separate attempt.
Daily generation diagnostics and suggested-concept writes apply only to
daily exercises.

## Saved reminders

The captured context can hold the engineer's open learner reminders.
`ReminderOffer.for` picks the ones the finished plan may read, after the
adjustments are resolved, and the draft carries that offer so a retry reads
the same one. `DailyPlan` is handed the context without them, so a reminder
cannot influence the kind, the assignment, the level or the size.
