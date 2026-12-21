# Daily recall

Daily recall gives the learner a brief chance to retrieve a concept from
earlier practice. After the initial engineering exercise appears on the
dashboard, an independent request can offer a single optional question
for the learner's local calendar date. Starting practice attempts to
record a skip at once. A press on the exercise turns the card invisible
straight away, keeping its space, so nothing moves under the finger. The
card collapses when the press ends: at the start of its click, before
the control's own handlers run, or on a cancelled press or a context
menu. Focus, typing or a change without a press collapses it at once.
Each collapse scrolls the page by the distance the answer form moved, so
the form stays where it was whenever the page has room to scroll back.
At the very top of the page there is no room, so the control acts and
then moves up. A press that never ends in one of those events, such as
one on the disabled Submit button, leaves the invisible card's space in
place until the next click anywhere. An existing practice draft
suppresses the card. When the server discovers saved practice on a later
offer request, it settles any open row as skipped. Practice, Add,
regeneration and submission can proceed while recall is unavailable or
still loading.

## Evidence and selection

Eligibility comes from answered sections on response dates earlier than
the recall date, submitted before the start of that local date.
`RecallEncounters::LIMIT` caps the scan at 180 prior submitted responses,
and `RecallHistory::LIMIT` caps the recall history at 180 earlier shown
recalls. The two count different rows, so each has its own limit. `RecallEncounters` and
`RecallHistory` each count days in the learner's own zone, as
`RecallObjectives.for` does, so a caller in another zone gets the same
answer. If the window contains no eligible encounter, omit the offer.
A failed review still leaves an answered encounter. The selector checks
each encounter's concept and bucket against the current vocabulary and the
account's accessible languages. Eligibility requires answered practice.
Published Learn material may supply question copy or facts.

Among safe candidates, the selector considers least recent offer first,
then difficulty, then oldest answered encounter in the window and finally
stable question identity. Difficulty requires incorrect answers or
uncertainty on at least two distinct dates for the same concept and
bucket. The selector scans up to 180 earlier recall records. Only future
recall selection reads these outcomes. Engineering exercises, assignments,
mastery, retention and difficulty continue to use their existing evidence.
The static bank answers every day that has no generated question.
Generated questions are written only while `DYNAMIC_RECALL` is on; see
"Generated questions" below.

## Safety and persistence

Each item lists the exercise contexts that permit it. The initial bank
permits recall beside build-versus-buy architecture exercises when the
item also clears its overlap checks. Selection requires a compatible context for every committed
section and checks direct and related overlap against the question's
reviewed conflict metadata. Unknown and malformed contexts suppress the
offer. Keep hidden exercise metadata and the recall answer key on the
server, and show no topic or explanation for a missing offer. Submit an
answer or choose uncertainty to see one brief corrective explanation.
Skipping closes the card.

The server checks the open question against the current exercise and
the account's current language before grading or returning feedback.
If a set or language change makes an open offer unavailable, the server
closes it. The day's existing record prevents a second offer. When the
first request has no safe candidate, the service creates no recall row.
A completed outcome stays recorded. Returning its feedback requires
another current exercise and language check. Future Add
and regeneration can overlap semantically with earlier recall text or
feedback. The safety rules reduce overlap with committed exercises at
selection time and cannot retract an earlier exposure.

The database enforces one `DailyRecall` row per account and local date.
The row records the question version and the exercise scope and revision
associated with the offer. An exposure timestamp records delivery by the
server and provides no measurement of whether the learner read the card.
The first terminal outcome wins across devices. A stale card for a
different date cannot change today's outcome. Changing the account time
zone changes the date used for the current request. Rows keep the date on
which they were created, so a return to a previously used date reuses the
record. Retain outcomes under the account data lifecycle and delete them
transactionally with the account.

The compatible reader resolves legacy rows from the exact bank version.
It can also resolve a generated row from its immutable question payload.
Generated questions can be reserved and prepared before exposure. Only a
ready row for the same exercise ID, local date, draft scope and manifest
revision can become offered. A browser cannot complete a row before
delivery. A malformed payload or changed exercise suppresses its offer
or feedback. A completed outcome remains recorded. An attempt without
exposure does not count toward recall history.

## Deployment

Daily recall builds on the first three daily-practice changes and their
existing rollout gates. The web service's pre-deploy migration creates
`daily_recalls` before
the new web version handles recall or account deletion. Worker jobs have
no new table dependency. The migration adds a separate table and leaves
generation and review formats alone. Once the web service records offers,
retain the table and the account deletion coverage in any web rollback.
The migration refuses database rollback while any recall row remains;
an empty table can be rolled back and reapplied. It locks the table before
checking, so concurrent writes cannot bypass the guard. The recall rows'
foreign keys require deletion before their accounts or exercises.

Ship dynamic recall in two releases. The compatibility release adds the
source and payload columns, relaxes selection and exposure timestamp
nullability for preparation, and accepts both record formats. Static
inserts still work with the database default during the web rollout.
The worker has no new dependency on these columns in this release.
Verify the migration and compatible web and worker processes before
shipping a writer. Once dynamic rows exist, keep this release or a
compatible descendant on rollback. Older readers cannot resolve dynamic
question IDs. The migration refuses rollback while any dynamic row
remains. Keep the existing account deletion fate for both sources.

The writer release adds `PrepareDailyRecallJob` on the worker and no
migration. To stop writing, unset `DYNAMIC_RECALL`; a queued job then does
nothing. A rollback below the writer release can leave queued
`PrepareDailyRecallJob` rows that the older worker cannot load, so unset the
switch and let the queue drain first, or discard those jobs. Ready and
offered dynamic rows need the compatibility reader, which every later
release keeps.

## Authoring and reviewing the bank

Open a content PR for changes to `config/recall_questions.yml`. Each
version needs a stable ID and version, a valid concept and bucket, a
self-contained stem, three or four choices with stable IDs, one correct
choice, a short explanation, source pointers and reviewed conflict
metadata. Cite hand-curated Glossary or Learn text or another source a
reviewer can consult. Verify any claim drawn from generated Learn text
against a trusted source. Retain historical versions for recorded
outcomes. Change an item by adding a new version so an old outcome
always has the same meaning. Add the new version fingerprint to
`spec/fixtures/recall_question_versions.yml` and keep existing fingerprints
for the immutability check.

Before enabling an item or a safety rule, have a human technical reviewer
check the claim and explanation, the plausibility of each distractor, the
uniqueness of the correct answer, the language scope and possible wording
ambiguity. Review the entire stem, all choices and the explanation against
every authorized exercise context, including related reasoning a learner
could use to infer a hidden answer. Review any new positive allow rule and
its exclusions. Add fixtures for direct and related overlap, hidden
kinds, malformed data and a representative safe case. Record approval in
the content PR. Automated schema and safety fixtures support the review.
The launch gate requires this human review, two independent implementation
reviews and full CI. The initial bank and positive safety rule are
proposed for human review.

## Research and product choices

The education rationale draws on the published work linked here.

Retrieval practice can support delayed retention. Multiple-choice
questions allow guessing and expose learners to distractors, which
makes immediate corrective feedback important. [Retrieval and delayed retention](https://pubmed.ncbi.nlm.nih.gov/16507066/) · [Corrective feedback in multiple-choice testing](https://pubmed.ncbi.nlm.nih.gov/18491500/)

Keeping recall brief limits extra reading, and making it optional gives
learners control over the session. One question per date is a product
choice. Sustainable engagement and transfer to engineering judgment
remain product assumptions. [Cognitive load](https://doi.org/10.1207/s15516709cog1202_4) · [Choice and motivation](https://selfdeterminationtheory.org/wp-content/uploads/2019/10/2008_PatallCooperRobinson_PsychBulletin.pdf)

## Objectives for generated questions

`RecallObjectives.for(user)` reads two kinds of evidence in the owner's
local time zone and current language slice. A scheduled finding on a prior
submitted day supplies its revalidated criterion, criterion version and opaque
finding key for reinforcement. A concept already due under the existing
retention policy supplies a retention objective with no finding or criterion.
The projection returns only these values, the purpose, concept and bucket.
Reading it changes no practice, grade or retention state. A question UUID
identifies one generated question. The objective identity uses the purpose, bucket, concept, criterion version
and criterion. It can recur across questions and source findings.

With the `DYNAMIC_RECALL` switch off, new offers come from the static
question bank. With it on, the generated-question writer below consumes this
projection.

## Generated questions

The owner approved this design on 2026-12-10. Decisions A to F below are
the owner's.

**The switch (A).** `DynamicRecall.enabled?` is true only when
`DYNAMIC_RECALL` is exactly `"1"`. It is off by default. With it off,
nothing queues a generated question and a queued job does nothing.

**When a question is written (D).** At most one recall row exists per local
date, and a generated question is written only on a day a set is generated.
After a scheduled `GenerateDailyExercisesJob` (the 8am hand-out, `scheduled:
true`) saves a new set, it queues `PrepareDailyRecallJob` at
`JobPriority::BACKGROUND` on `provider_calls`. A set the learner starts from
the dashboard or the generate button queues none, and keeps the static card.
That learner is waiting on the page: the job would reserve a `running` row,
the page would get `omitted`, the learner would start typing, and the offer
would then withdraw the ready question, so the account pays for two to four
calls and sees no card. The owner decided this on 2026-12-10. Regeneration,
Add and the offer request queue nothing, and no scheduler is added.

**Choosing the objective.** `RecallObjectivePick` is pure. It keeps an
objective only when the learner answered its concept and bucket on an
earlier submitted day (`RecallEncounters`, the rule the static bank uses
too). It drops an objective whose concept a section of today's exercise
carries, and the reinforcement objective whose finding today's exercise
targets (`plan_notes["finding_target"]`). It prefers the least recently
recalled concept, then reinforcement over retention, then a stable order.

**Capture, call, commit.** `DailyRecallPreparation` reserves a `dynamic`
row in `running` state under the user lock, bound to the exercise id,
local date, draft scope and manifest revision, with `selected_at` as the
claim. It reserves nothing once the learner has started practice
(`DailyResponse#practice_started?`, the same rule the offer uses), since the
offer would withdraw the question. It calls the provider with no lock held. Under the lock again it
stores the question `ready` only when the claim, the exercise snapshot
(`DailyRecall#snapshot_matches?`, which includes the date) and the objective
are all still current. `docs/code-notes/app/services/daily_recall_preparation.md`
has the details.

**Routing (B).** The question and its check are separate calls,
`generate_recall_question` (assistance) and `judge_recall_question`
(judging), so each follows the learner's saved model preferences. Neither
has its own route, so with Provider defaults each provider's default route
answers. For an Anthropic key that is Sonnet.

**What the provider sees.** `RecallQuestionPrompt` gets the objective's
concept, purpose and, for reinforcement, the missed criterion's description,
the language's coach, and today's sections through `SectionContext.render`.
It never sees an answer key, learner notes, a level, a track or another
recall row. `RecallJudgePrompt` gets only the stem, the choices and today's
sections, never the correct choice or the explanation.

**The boundary.** `RecallQuestionIngest` sets the concept, bucket and
purpose from the objective, shuffles the choices on the server, assigns ids
a to d, refuses a stem that holds the correct answer, and requires the
result to pass `RecallGeneratedQuestion`. The stored payload format and its
`schema_version` are unchanged.

**The blind check.** The judge answers the question and flags ambiguity
or a hint at today's exercise. `RecallJudgment` accepts the question only
when its pick matches the key and nothing is flagged. A rejection buys one
more question and check, and a second rejection ends the attempt.

**On failure (C).** Every failure releases the reservation. A rejected
question, a provider or setup error, any other exception during the call, a
changed set and a withdrawn objective all delete the never-shown reservation
under the lock, so the static bank can still offer a question that day. An
exception other than a provider or setup error is raised again after the
delete, so the job still fails. A row another caller now holds is left alone.

A worker that dies during the call runs no rescue, so its row stays
`running` and the offer would omit the card for the rest of the day. The
offer therefore deletes a `running` row older than
`DailyRecall::PREPARATION_STALE_AFTER`, the worst case of the job's calls
from `CallProfiles` plus `DailyExercise::WRITE_MARGIN`, and goes on to the
static bank. It takes the user, exercise and recall row locks the commit
takes and checks the age on the locked row. A job that somehow outlived its
worst case finds its row gone at commit and writes nothing (#949).

**An objection after the question is ready (E).** At offer time a `ready`
reinforcement question is withdrawn, and the card omitted, when no current
reinforcement objective has its concept and bucket. A retention objective
for the same concept and bucket does not keep it: the question asks about
the point the learner missed, and an upheld objection removed that point.
The owner decided this on 2026-12-10. The payload stays at
`schema_version` 1.

**Exercise kinds (F).** A generated question is allowed beside every
exercise kind. It skips the static bank's context allowlist. Safety comes
from public fields only, leaving out today's concepts, and the judge.

**Activation.** The owner sets `DYNAMIC_RECALL=1` on web and worker once
both run the release that contains this writer. The worker reads it to
write questions, and web reads it to show the privacy page's
generated-recall paragraph.
