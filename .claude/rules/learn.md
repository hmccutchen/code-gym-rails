---
paths:
  - "app/models/recall*.rb"
  - "app/models/daily_recall.rb"
  - "app/services/daily_recall_session.rb"
  - "app/prompts/recall_*_prompt.rb"
  - "app/services/daily_recall_preparation.rb"
  - "app/jobs/prepare_daily_recall_job.rb"
  - "app/clients/dynamic_recall.rb"
  - "app/controllers/daily_recalls_controller.rb"
  - "app/javascript/controllers/daily_recall_controller.js"
  - "app/views/dashboard/_daily_recall.html.erb"
  - "config/recall_questions.yml"
  - "spec/**/*recall*"
  - "app/controllers/{learn,learn_lessons,concept_references,concept_drills,progress}_controller.rb"
  - "app/controllers/concerns/learn_scope.rb"
  - "app/models/{concept_reference,concept_lesson,concept_group,concept_book_sources,learn_lessons,glossary,hand_written_learn_text,section_kind_guide,recognition_guide,featured_concept,rung_ledger,progress_standing_evidence,concept_hosts,worked_example,ladder_coverage,concept_exposure_index,learn_search_terms}.rb"
  - "app/models/featured_concept_pick.rb"
  - "app/prompts/{concept_reference_prompt,recognition_guide_prompt,explain_differently_prompt}.rb"
  - "app/jobs/{generate_concept_reference_job,generate_recognition_guide_job}.rb"
  - "app/helpers/{featured_concept,concept_references,concept_drills,progress,section_kind_guide,glossary,learn_search}_helper.rb"
  - "app/views/{learn,learn_lessons,progress}/**"
  - "app/views/shared/{_concept_reference,_featured_concept,_review_short_version}.html.erb"
  - "app/views/responses/{_featured_marker,_kind_about,_kind_guide}.html.erb"
  - "app/javascript/controllers/{concept_alternates,learn_filter,write_up_control,glossary}_controller.js"
  - "spec/**/*{learn,concept_reference,explain_differently_prompt,featured,progress,rung_ledger,recognition,lesson,book_source,kind_guide,glossary,hand_written}*"
  - "app/models/concept_vocabulary.rb"
---

# Learn, Progress and the featured concept

[Daily recall](../../docs/decisions/daily-recall.md) draws from a static,
versioned bank. Questions and compatible contexts require human review
before launch. With `DYNAMIC_RECALL` exactly `"1"`, `PrepareDailyRecallJob`
writes one generated question after a scheduled set is saved, never a
click-started one (owner decisions
A to F in the decision doc). `RecallObjectivePick` keeps answered concepts
and drops today's concepts and targeted finding. The prompts read today's
sections only through `SectionContext.render`, never an answer key, learner
notes, level or track. `RecallQuestionIngest` and `RecallJudgment` are the
boundaries. A failed question deletes its never-shown row, the offer deletes a
`running` row older than `DailyRecall::PREPARATION_STALE_AFTER` under the
commit's locks, and the offer
withdraws a ready reinforcement question with no current reinforcement objective on its concept and bucket. Earlier answered submitted sections within the bounded history establish
eligibility. Unknown or spoiler-prone contexts omit the offer. Keep the answer key,
explanation and exercise conflict metadata on the server. Release the
explanation only after a valid answer or uncertainty and a current
safety check.

Drill copy follows validated protected-practice enrollment. Enrolled drills
compete with practice and retention; they promise no extra/next slot and
survive comfortable eased work until normal success. Reservations remain
admission only; Stop preserves practice requests. Never display mastery
tier or hidden concept identities in the generic practice notes. See
`docs/decisions/protected-practice-opportunities.md`.

Drill controls read active and reserved accepted intent through
`ConceptDrills`. Reserved concepts show “review pending”, explain that they
are not currently prioritized, and retain Stop. Never infer reservations or
capacity from JSON in a view, or treat a reservation as planning input.
Start actions map the outcome and admission projection returned under the
user lock, never a post-command query. The bang commands retain booleans
and `LimitReached`. Corrupt selected in-slice suffixes explicitly fail the
Learn read or drill action; never omit them or invent spare capacity.
See `docs/decisions/daily-mastery-reconciliation.md`.

Each entry states what a change must not break. An entry that names a
`docs/decisions/` doc has its full reasoning, measurements and history there;
read it before changing that area.

- **Learn content belongs to each user** (`docs/decisions/learn-content-per-user.md`):
  `ConceptReference` is keyed on `(user_id, concept, language)` and
  `RecognitionGuide` on `(user_id, group_key)`; every row has an owner
  (`user_id` is NOT NULL). Every reference and guide is written as its
  user's own row, and every reader goes through `user.concept_references`
  or `user.recognition_guides`, directly or through
  `ConceptReference.indexed_for(user, ...)` or
  `RecognitionGuide.indexed_for(user, ...)`, which index the user's own rows
  by key, never another user's. The admin promote check alone counts any
  row.
- **Alternate framings of a concept reference**
  (`docs/decisions/alternate-framings-of-a-concept-reference.md`): A control
  inside a concept reference asks
  `ConceptReferencesController#explain_differently` for another explanation,
  capped at `MAX_ALTERNATES_PER_CONCEPT`. It reaches only the user's own
  row (`current_user.concept_references`), and a teammate's row answers 404.
  Nothing is persisted and the `ConceptReference` row is never written.
  `AiService#explain_concept_differently(user, reference, prior_alternates:)`
  takes no exercise, response or section, since it runs before submission; a
  spec pins that signature. The reply carries the framing as plain text and as
  escaped, glossary-wrapped HTML; the page shows the HTML and sends the plain
  text back as `prior_alternates`.
- **The Learn tab** (`docs/decisions/the-learn-tab.md`): `/learn` lists every
  concept in the user's slice by `user.language`, never `#language_for_today`,
  and shows explanations before first exposure on this tab only.
  `ConceptReference` is keyed on `(user_id, concept, language)`, and every
  row has an owner. Guide, ladder and
  `lesson` come from the same
  `#generate_concept_reference` call, outside its required fields, except
  that a ladder press on a row with reference text writes only the ladder
  (`#generate_concept_ladder`, which requires all four rungs and takes no
  exercise or response; `difficulty-targets-and-locks.md`, #800);
  `ConceptReference::REFERENCE_FIELDS` stays unwidened, `TRADEOFF_CONCEPTS` is written
  out, and "seen" reads `ConceptExposureIndex#count`, never `ConceptMastery`.
  The review's short version reads the tagline, explanation, code example
  and guide fields too (`shared/_review_short_version`), so a change to
  them checks the review as well.
  Every prose reference field renders through `glossary_wrap`, and the wrapper
  never touches code (`code_example`, a worked example's code, `<code>` spans).
  A word in `Glossary::FORMS` resolves to its key's definition, and a new entry
  is one sentence of at most 180 characters.
  An answer-form section's prose goes through `section_glossary_wrap`
  (`docs/decisions/gap-kinds-hold-hints-until-submission.md`), which
  leaves it plain before submission when the kind's
  `.glossary_shown_before_submission?` is false: plan review and ambiguity hunt,
  whose hidden answers are the kind of gap a definition names (#564).
  Every kind with an answer key has a recorded value, and a spec fails on a
  new keyed kind until it has one. `pseudocode_to_code` keeps its tooltips:
  its missable requirements are stated in the problem statement, so a
  definition can't reveal one.
- **Write-up jobs and the queue** (`docs/decisions/learn-content-per-user.md`,
  L3b): Learn's bulk presses queue at `JobPriority::BACKGROUND`, never ahead
  of a scheduled set, and a single-concept click at `JobPriority::CLICK`.
  `GenerateConceptReferenceJob`'s permit key starts with the priority, so a
  click is never discarded for a queued press, and the job takes an
  `AdvisoryLock` claim on user, language and concept before its call, so
  the two make one provider call. A job that finds the claim held or the
  row written calls nothing. A ladder press passes `part: "ladder"` through
  the same job, permit and claim; `ConceptReference.wanted_write` decides
  which write applies, and `.write_ladder_for` writes only `LADDER_FIELDS`
  under the same lock order as `.write_for`. A later full rewrite keeps a
  stored ladder when its reply has no complete one. Learn offers the ladder
  only on a row that is `#ladder_addable?`, the predicate the write checks.
  `GenerateRecognitionGuideJob` keeps its discard permit, since only a press
  queues a guide.
- **Recognition guides** (`docs/decisions/recognition-guides.md`): Each named
  `ConceptGroup` or language-independent bucket gets one
  `RecognitionGuide` per user on how to look for that kind of problem. It
  teaches a
  process and never defines a concept or hints at a defect:
  `#generate_recognition_guide(user, group_key)` is handed no exercise,
  response or history. All three fields are required, rows are never
  rewritten, and nothing else reads a guide. Debugging is offered since
  CG-01.14, so its bucket is in `ConceptBucket::LANGUAGE_INDEPENDENT` and
  gets a recognition guide, Learn lists its concepts and Progress shows
  their rungs; its hand-written guide is `debugging_from_symptoms`
  (`LearnLessons.for_kind("debugging")`).
- **Book citations** (`docs/decisions/book-citations.md`):
  `ConceptBookSources` maps a concept to an array of hand-curated reading
  pointers (title, author, coined term), shown only on `LearnController#show`.
  It must never reach a provider prompt (a spec pins this), and
  `ConceptReference::REFERENCE_FIELDS` and `ConceptReference::GUIDE_FIELDS` stay untouched by it.
  A pointer names a term the book coined, never a chapter or page number.
- **Hand-written lessons** (`docs/decisions/hand-written-lessons.md`):
  `LearnLessons` holds static lessons for Learn-only concepts in no
  vocabulary, rendered at `/learn/lessons/:lesson`; they never reach a
  provider, generation, `ConceptMastery`, retention, drills or Progress. A
  lesson that lists `kinds:` is that kind's reasoning guide
  (`designing_from_requirements` for System Design); `LearnLessons.for_kind`
  names it, the section card links to it, and nothing requires or records
  reading it. A lesson's `guided_kinds:` (`LearnLessons.for_guided_kind`)
  links it only from an unsubmitted Guided section of that kind, never from
  one practising a scheduled finding, with the same wording whatever the
  section holds: `reading_unfamiliar_code` on Guided Code Review (CG-07.4). Every
  static reader-facing module is listed in `HandWrittenLearnText::MODULES` and
  answers `.learn_text`, which a spec holds to the plain-language standard's
  checkable rules.
- **Searching the Learn list** (`docs/decisions/learn-search.md`): the
  `learn-filter` controller scores each entry in the browser against its
  `data-search`, which `LearnSearchHelper#learn_search_text` builds from the
  humanized name, the group heading shown, the bucket name,
  `Glossary.forms_for` and `LearnSearchTerms::SYNONYMS`, and never from
  reference text. Every query word must match; a word under 5 letters needs
  an exact or prefix match, 5 to 7 letters allow 1 edit, 8 or more allow 2.
  Entries hide in place and sort by score within their group, back to page
  order when the field clears. `LearnSearchTerms` is read only by the
  helper, and a synonym naming a family (`solid`) goes on every member the
  vocabulary holds.
- **What each section kind is**: `SectionKindGuide` holds a hand-written
  summary, a short example and a one-line `short` summary for every
  registered kind. The summary and example are shown in an "About"
  disclosure. Setup's Exercise mix shows one for every kind, always. The
  answer form shows one under a section's summary only until the user has
  answered that kind on a submitted day (`DailyResponse.answered_kinds_for`,
  read from submitted `section_ratings` keys, with no column of its own); the
  submitted dashboard and History never show it as a disclosure. Each row of
  a daily card's swap sheet shows the kind's `short` line, and the checked
  row also shows its example, both read from `SectionKindGuide`; a spec
  requires a one-sentence `short` for every kind. Like `ConceptBookSources` it
  is never sent to a provider, and a spec fails if anything below the views
  but `HandWrittenLearnText` names it. Each example says what the engineer
  sees and is asked, never an answer, and the ambiguity hunt's names no gap
  and no kind of gap, since the real ones are that section's hidden answer
  key. Its keys must equal `ExerciseSection.keys`, so a new kind fails a spec
  until it has copy.
- **Some sections hide their concept until the day is submitted**
  (`docs/decisions/bug-hunt.md`,
  `docs/decisions/gap-kinds-hold-hints-until-submission.md`):
  `ExerciseSection.concept_shown_before_submission?` is false for a `bug_hunt`
  section and for every plan review and ambiguity hunt, whose concept is the
  category of the hidden gap. `DailyExercise#concepts_withheld_before_submission`
  is the one list the page reads: no section whose concept is on it renders
  a concept reference or featured marker before submission, and the
  dashboard's featured callout is left off when it features one
  (`featured_callout_shown?`), and so is Learn's featured block
  (`featured_shown_beside_todays_set?`, the current set from
  `User#current_exercise`). A
  `bug_hunt` goal line is plain text, never
  glossary-wrapped. A request spec fails if the concept's name appears
  anywhere on the unsubmitted dashboard. Generation also leaves the week's
  featured concept out of those sections (#687,
  `docs/decisions/the-weekly-featured-concept.md`), so the callout is left off
  only as a guard.
- **The weekly featured concept**
  (`docs/decisions/the-weekly-featured-concept.md`):
  `FeaturedConcept.for(user)` stores one met concept per user per week
  (`week_of`, the user's Monday), picked by the pure `FeaturedConceptPick`
  from `RungLedger` and exposure, never `ConceptMastery`, drills or pause
  state. `#still_met_by?` re-picks a stale row on read, the insert keeps its
  SAVEPOINT for the unique-index race, it never calls a provider, and
  `#marks?` is the one marking rule. `#featured_tagline_shown?` holds the
  reference's tagline back on the dashboard until the day is submitted, since
  it can name what a section asks the engineer to find.
- **The Progress page shows the rung each concept is held at**
  (`docs/decisions/the-progress-page-shows-the-rung-each-concept-is-held-at.md`):
  `/progress` shows the rung each concept is held at, with concepts grouped
  inside each bucket as Learn groups them. `RungLedger` is the one rule: pure over the responses given, never
  compares to today, uses reviewed normal-demand sections (`SectionDemand.normal?`) and co-favourable
  ratings, and shows `developing_toward` between rungs. The page never shows
  tier, `ConceptMastery`, drills, streak or bucket totals; hosts come from
  `ConceptHosts`.
- **Progress is grouped by capability family**
  (`docs/decisions/capability-families.md`): buckets fed by several families
  come first with a "Comes up in ..." line, then one section per family
  under an h2. A bucket with several groups is headed at h3; a single-group
  bucket shows as one disclosure, so today the page has no h3. Code Review owns no bucket and has no heading.
  Concepts inside a bucket still group as Learn groups them.

A finding's teaching link targets a lesson section by `LearnLessons.section_anchor`, a concept page, or a recognition group's Learn block, and never shows on Today's unsubmitted scheduled section. See [Targeted teaching](../../docs/decisions/targeted-teaching.md).

Progress shows a cued comparison only when the immediate attempt’s addressed result and both answer excerpts still match the learner’s uncontested source and frozen work. Label the immediate date as the start of practice. See [Finding-specific practice](../../docs/decisions/finding-specific-practice.md).

For scheduled comparisons, use the uncontested source and both verified answer excerpts. Count days between exercise dates and show the recorded support. The historical review keeps its original assessment.

Progress’s Recent exercise levels disclosure compares saved plan levels with
recorded artifact levels through `PracticeLevelEvidence`. Missing history stays
unrecorded. These stamps describe intended demand and add no progression credit.
See [Progress standings](../../docs/decisions/the-progress-page-shows-the-rung-each-concept-is-held-at.md).

Progress shows demand-observation explanations and public citations only through the owner’s submitted, answered, assessed work and a current verified `DemandJudgment` envelope. Escape both fields; uncertain observations have no citation. See [Delivered demand observations](../../docs/decisions/delivered-demand-observations.md).

Progress qualifies historical standings with actual ledger-selected source
context inside existing group disclosures. `ProgressStandingEvidence` hydrates
only selected owner-scoped full reviews and assistance; keep the ledger's
ratings-only query and verdicts unchanged. Use existing exact objection/help
readers, show unknown help explicitly and never infer current independent
proficiency. See the Progress-standing decision and final advancement policy.
