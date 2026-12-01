# Daily recall

Daily recall gives the learner a brief chance to retrieve a concept from
earlier practice. After the initial engineering exercise appears on the
dashboard, an independent request can offer a single optional question
for the learner's local calendar date. Starting practice hides the card
immediately and attempts to record a skip. An existing practice draft
suppresses the card. When the server discovers saved practice on a later
offer request, it settles any open row as skipped. Practice, Add, regeneration
and submission can proceed while recall is unavailable or still loading.

## Evidence and selection

Eligibility comes from answered sections on response dates earlier than
the recall date, submitted before the start of that local date.
`DailyRecallSession::HISTORY_LIMIT` caps the scan at 180 prior submitted
responses. If the window contains no eligible encounter, omit the offer.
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
Recall scoring and selection use the repository bank.

## Safety and persistence

Each question lists the exact exercise kind and concept pairs that can
accompany it. Architecture, Pattern and Challenge can qualify when their
required fields are usable. The exercise concept must belong to that kind's
vocabulary in the generated language. Every active section must qualify for
the same question. Kinds that withhold a concept or carry an answer key
remain excluded. Parsons also stays excluded because the stored order is
the solution. An unexpected registered key field blocks recall even when
its value is empty.

Review a pair by comparing the assessed reasoning with the stem, choices
and feedback. An API versioning exercise asks about preserving a contract
across clients, so a question about JavaScript loop bindings can be
compatible. An invoice query exercise can assess who is allowed to see a
record, so the invoice authorization question is outside that context.
Use exclusions for specific assessed mechanisms, including related cues
in starter code, hints and nested references. The same concept always
blocks recall. Unknown contexts and malformed sections omit the offer.
The question's key, explanation and conflict metadata stay server-side.
An answer or uncertainty can reveal brief corrective feedback. Skip
closes the card.

The three original questions keep their recorded versions and their
original contexts. The expanded bank adds Ruby/Rails, JavaScript and
shared Architecture topics. Pattern and Challenge still need explicit
per-question pairs. The default Code Review and Design Comparison
kinds carry keys, so this policy provides no offer beside those kinds.
Coverage figures from fixtures describe the tested cases. Actual coverage
depends on the exercise mix, history, generated text and when practice
begins.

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
foreign keys require deletion before their accounts or exercises. The expansion needs no
schema change. A web rollback to the original bank can invalidate an open
offer for a new question, or refuse its answer from a tab left open.
Completed outcomes stay recorded. Keep the recall table during rollback.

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
every authorized exercise context, including reasoning a learner could use to infer a decisive answer. Treat tangential topic similarity as a reason to inspect the pair for a concrete cue. Review any new positive allow rule and
its exclusions. Add fixtures for direct and related overlap, hidden
kinds, malformed data and a representative safe case. Record approval in
the content PR. Automated schema and safety fixtures support the review.
The launch gate requires this human review, two independent implementation
reviews and full CI. Expansions require the same human approval for the new questions and positive contexts.

## Research and product choices

The education rationale draws on the published work linked here.

Retrieval practice can support delayed retention. Multiple-choice
questions allow guessing and expose learners to distractors, which
makes immediate corrective feedback important. [Retrieval and delayed retention](https://pubmed.ncbi.nlm.nih.gov/16507066/) · [Corrective feedback in multiple-choice testing](https://pubmed.ncbi.nlm.nih.gov/18491500/)

Keeping recall brief limits extra reading, and making it optional gives
learners control over the session. One question per date is a product
choice. Sustainable engagement and transfer to engineering judgment
remain product assumptions. [Cognitive load](https://doi.org/10.1207/s15516709cog1202_4) · [Choice and motivation](https://selfdeterminationtheory.org/wp-content/uploads/2019/10/2008_PatallCooperRobinson_PsychBulletin.pdf)
