# app/models/exercise_section.rb

## `MAX_TEACHING_NOTE_LENGTH` and `.usable_teaching_note?`

The prompt asks for a hint of one or two sentences. A provider once returned a
note that ran on for hundreds of words and ended in repeated "Done. . . . End.",
and it reached the page because nothing bounded the field. The limit is several
times the longest hint the prompt asks for, so it catches a runaway reply
without touching a real hint. `ProblemSetIngest` drops a note past it, because
a hint is optional and a cut-off runaway is still not a hint, and
`JudgeVerdict` checks a rewritten note too, because an edit is applied after
ingest. It discards a rewritten note past the limit and keeps the rest of the
edit. Refusing the whole edit would count as a judge failure, which loses the
judge's other rewrites and drops the whole section for a kind that cannot ship
unjudged.

## `.all`

This list sets the enumeration order. Anything that derives a Hash or an Array from it keeps the order it already had, so append new kinds rather than reordering.

## `.thirds` and `.fourths`

These lists are in precedence order, which differs from enumeration order. When a `problem_set` holds more than one third key, or more than one fourth key, the first kind in the list wins.

## `.present?`

A provider can emit a key holding null or a bare string beside the real section, so a key counts as present only when its value is a Hash.

## `.layout`

The layout's order is the generation prompt's section order and the page's section order. The default pair must therefore come out as `code_review`, `design_comparison`, `pattern`, `third`, `fourth`, exactly the order of the old `.slots`; the prompt and page snapshots hold it, and a change there shows up as a snapshot diff. `docs/decisions/daily-kinds.md` has the full rule.

In a day's plan, every slot except a daily kind's may be empty, meaning the day does not include it.

## `.optional_slots`

Each pooled slot is its kinds minus the pair, and a slot left empty is dropped. A daily fourth-slot kind leaves the other fourths in the `fourth` slot, so they rotate beside it. Historical sets with no `section_order` read their active sections through this layout; a production check on 2026-12-10 found no stored set that reads differently since the `fourth` slot stopped emptying (`docs/decisions/daily-kinds.md`, last section).

## `.default_daily`

The registry states which kinds form the default pair, and `DailyKinds::DEFAULT` reads it from here. The dependency runs one way: the registry never reads `DailyKinds`.

## `.pickable`

The kinds a plan can ever hold for a pair: the pair plus every kind in its optional slots, in registry order. Every kind sits in the pair or in an optional slot, so it is every kind for any pair; it stays the one place that says so. `KindPreferences#offered` takes it and removes excluded optional kinds, and keeps only the daily kinds when the Daily sections setting leaves nothing to rotate; `LadderCoverage`, the Progress page and the level-suggestion card read that answer through `KindPreferences.offered_to`.

## Named Add choices

Each kind lists its named Add variants in `.addition_variants`, and
`.addition_variant(key)` finds one by its choice token. Code Review lists
its four `ReviewType`s, PR Review and Bug Hunt; every other kind lists none.
`.standing_variants` (and `.standing_variant(key)`) is the subset Setup
offers as a standing choice, which for Code Review is every type but Bug
Hunt. `.type_control?` says whether a kind has any, so Setup shows a type
select for it and `SectionKindSettings#keep_unrendered` keeps the stored
types of every other kind. The picker, request handler, Setup and worker read those lists to
associate a learner's choice with its section kind, so a new variant is a
new entry, with no branch on the kind in shared code. Each variant answers
`key`, `eligible_context?(language:, rung:, existing_concepts:)`,
`plan_fields(roll_mode:, source_for:)` and `delivered?(section, plan:)`: it
owns its eligibility, the plan fields that pin its format, and the check that
recognizes it on a delivered section, from the section's marker or, for a
type with none, from the plan that produced it. A variant ignores the inputs
it doesn't need.

## `.rotatable`

Setup reads the optional slots for the regular pair. A single-kind slot participates in automatic selection alongside other optional kinds, so its weight and exclusion are configurable too.

## `.find`

`.find` never raises, since a provider can put arbitrary keys in a jsonb payload.

## `.for`

The base class carries every facet's default, so `.for` returns it for an unknown key and callers need no `find(key)&.facet || default` fallback.

## `.excluded_vocabulary_keys`

The exclusion applies at generation time only. Ingest still accepts an excluded concept, since rewriting a real tag would destroy history.

## `.narrow_vocabulary`

A nil rung means the caller does not know the rung. A kind that narrows by level then returns its strictest list.

## `.review_context`

The base class raises because a kind that returned nothing would produce a review missing its context, with no signal that anything went wrong.

## Judge facets

`.judge_task`, `.discovery?`, `.prose_fields`, `.judge_guidance`, `.judge_hidden_fields`, `.judge_attachment`, `.rejudge_edits?`, `.judge_solve_options` and `.solve_matches_key?` are read only by the judge (`AiService#judge_section`), never by the draft prompt or by grading. How many retries a rejection buys is a plan fact (`DailyPlan::Result#judge_retries`), not a kind facet.

## `.improved_code_label` and `.improved_code_prose?`

The defaults describe corrected source code. A kind whose improvement is prose overrides both.

## `.improved_code_instruction`

The review prompt's `improved_code` field line reads this, in the graded prompt (`answered: true`) and in an unanswered section's walkthrough (`answered: false`). The default names the label, or asks for an empty string when the kind has no improved code. Pattern, plan review, pseudocode to code and a multi-file code review override it, and a grading note never repeats it, since the walkthrough leaves grading notes out (#642). Pseudocode to code words its walkthrough without "their plan", since nobody wrote one.

## `.miss_reason`

The review prompt reads this only in a graded section, and only while `REVIEW_MISS_REASON` is on. It names what a "missed" entry's reason is about for the kind, and `ReviewPrompt::MISS_REASON` wraps it. The default is nil, so a kind that hasn't opted in gets no line. Challenge, architecture, pattern, ambiguity hunt and pseudocode to code override it. The walkthrough never reads it.

## `.titled_label?`

This is false for kinds whose `problem_set` entry carries no title of its own.

## `.diagrammable?`

This is false by default, because a diagram is safe to show before an answer only where it restates what is already on screen.

## `.default_scaffold`

A nil default marks a kind that is never pre-filled and never has labels stripped from its answer.

## `.scaffold_template`

The labels are joined with blank lines between them so the scaffold reads as a form to fill in.

## `.clean_answer`

The first step of `DailyResponse.normalize_answers`: it cleans an answer and clips it to `UserText::MAX_ANSWER_LENGTH` before `.decode_answer` sees it. A kind whose answer is an encoding overrides it to clean the decoded parts instead, since clipping or normalizing the encoded text can break it (`StructuredAnswer::Kind`).

## `.decode_answer`

Returning nil drops the section from the payload, rather than storing something unreadable over the draft.

## `.label_lines`

The label lines in an answer that are not the learner's own words. The default is `.scaffold_labels`; Guided Debugging names every stage role's questions, since its open stage's labels change as stages freeze. Only `.substantive_answer` reads it.

## `.substantive_answer`

Removes the `.label_lines` only to decide whether an answer holds anything; `.answer_for` and `.answer_in_words` keep the labels, so a prompt reads each answer beside the question it answers. Labels are matched against whole stripped lines, so a label the user edited becomes their own text and counts toward the answer.

## `.answer_in_words`

The answer as a prompt that discusses it after review reads it: the explanation, the follow-up and learner item extraction (`DailyResponse#answer_in_words`). The default is `.answer_for`. A kind whose stored answer is an encoding overrides it, as System Design does for a Guided answer, so shared code never branches on kind and `.answer_for`'s stored shape stays what grading and `FindingTargetGrade` compare.

## `.refusal_codes` and `.refuse!`

A kind's `.reject_unusable!` refuses through `.refuse!(code, message)`, which raises `ProviderError::UnusableSectionError` with the code `<kind>.<code>`. `.refuse!` raises `ArgumentError` for a code the kind's `.refusal_codes` doesn't list, so the list is every way the kind can refuse. Ingest keeps the code on its `Unusable` entry, and a retry's prompt maps it to a fixed line (`GenerationPrompt::RetryReasons`, #610). A code that names which check failed lists its failure names in `.refusal_failures` (empty by default; Code Review returns `PrReview::FAILURES`), and `.refuse!(code, message, failure:)` then requires one of them, refuses one for a code that lists none, appends it to the message and carries it on the error, whose `#retry_cause` is `<kind>.<code>.<failure>`. A new check needs a code in the list and a line in that table. `refusal_codes_spec` reads each kind's source and fails on a `refuse!` code the list doesn't hold, a listed code no `refuse!` uses, or a plain `InvalidResponseError` raise, which would reach a retry with no code; `generation_prompt_retry_reasons_spec` then fails until the table has the line.

## Stage hooks

`.stage_count`, `.staged?`, `.open_stage`, `.visible` and
`.with_frozen_stages` let shared code treat every kind as staged, so it never
branches on Debugging. Every other kind has one stage, opens stage 1 and is
not staged; `.staged?` is the one test for "has a later stage". The base
`.visible` strips every answer-key field, so `DailyExercise#visible_section`
is safe for the page and a pre-submission prompt whatever the kind; a
per-kind table in `exercise_section_spec` holds both. A kind may hide more:
Architecture's `.visible` also drops a Guided section's `reference`, which
is not an answer key but answers its steps. Every `.visible` names both of
its keywords, `through:` and `answer:`, rather than taking `**`, so a
misspelt keyword raises instead of being dropped; the same per-kind table
holds that.

`.reference_opens_before_answer?(section)` takes the stored section, with no
default. Architecture's answer depends on it, and a call without one would
have answered as for an Independent section.

## `.recall_context?`

The registry default denies a recall context. A kind that opts in checks
whether the committed section has enough usable text for overlap checks.
`RecallSafety` also requires the concept to be public before submission,
the absence of answer-key fields and positive per-question authorization.

## `.immediate_finding?` and `.finding_judge_note`

`.immediate_finding?` (true by default) says whether a finding the kind
started may be practiced at once in a short task; `ImmediateFindingPlan.eligible?`
reads it, and Debugging says no. `.finding_judge_note` (nil by default) is a
line the finding judge's prompt adds for the kind, so `SectionJudgePrompt`
never branches on kind; Debugging's says stage 1 is meant to be
underdetermined.

## `.mastery_evidence?`

A guided section (`SupportModes.guided?`, read from the server's
`support_mode` stamp) is never mastery evidence, for any kind, so a kind
that gains a Guided mode cannot forget to keep it out of `ConceptMastery`,
`RungLedger` and finding sources. Every other section is evidence unless the
kind overrides the hook, as Code Review does for a `bug_hunt` section. An
override calls `super` first, so the guided rule holds whichever class
answers; a spec asks every kind about a guided section.
Ingest stamps `support_mode` only on a kind whose `support_variants` offer
that mode (`.support_mode?`), so for every other kind the base answer is still true.

`.support_choice_apart?` is true for a kind with support variants none of
which is a standing variant, so its Setup choice of Guided or Independent
can't live in `section_kind_variants`. Code Review is the one such kind,
since its slot holds the review type; its support choice lives in
`users.section_kind_support_modes`. `SectionKindSettings` and
`DailyPlan::SupportMode.standing` both read this predicate, so they agree on
which column holds a kind's choice.

## `.prompt_context`

A kind's own lines for `SectionContext`, nil by default. `SectionContext`
asks every kind, so a hook reads only fields its own kind writes and returns
nil for any other section.

The nested `DifficultyDefinition` value lives in `exercise_section/difficulty_definition.rb` and keeps its existing constructor and text rendering. Demand mode and public citation fields are registry capabilities; ordinary Plan Review supplies its own mode and plan excerpt fields.
