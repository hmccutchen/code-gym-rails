---
paths:
  - "app/models/concept_mastery/**"
  - "app/models/{essential_review_entry,finding_source,finding_target_grade,finding_review_evidence,immediate_finding_grade,finding_resource,section_aids}.rb"
  - "app/prompts/{finding_source_prompt,finding_target_prompt}.rb"
  - "spec/**/*{finding_source,finding_target_grade}*"
  - "app/services/{response_review,review_grading}.rb"
  - "app/clients/{review_prose_judge,review_approach_paragraph,review_miss_reason,review_takeaway_presentation,ai_service}.rb"
  - "app/prompts/{review_prose_judge_prompt,review_prompt,difficulty_prompt,prompt_standards,pr_review_prompt,variant_prompts}.rb"
  - "app/models/{review_prose_verdict,rubric_check,daily_response,review_follow_up,review_short_version,review_takeaway}.rb"
  - "app/controllers/{responses,review_objections}_controller.rb"
  - "app/models/review_objection.rb"
  - "app/views/review_objections/**"
  - "spec/**/review_objection*_spec.rb"
  - "app/views/shared/{_ai_review,_review_short_version}.html.erb"
  - "app/views/responses/{_submission,_review_in_progress,_answered_sections}.html.erb"
  - "app/views/review_mailer/**"
  - "app/helpers/review_helper.rb"
  - "app/mailers/review_mailer.rb"
  - "spec/fixtures/{review_calibration,review_judge}/**"
  - "spec/**/*{review,rubric,grading,difficulty_prompt}*"
  - "app/models/exercise_section/**"
  - "app/models/{concept_mastery,rung_ledger}.rb"
---

# Review and grading

Immediate finding grading uses a single sensitive `review_response` request on the learner’s grading route. The claimed immediate-attempt row supplies the frozen answer and the public task. Verify its source, criterion, whole-artifact digest and both cited spans. A malformed verdict is a grading failure. A valid insufficiency is feedback. Immediate grading supplies no ordinary grade or finding resolution.

Finding-specific practice uses optional evidence on the ordinary section-grade call. A source citation can identify one essential point. A delivered target must match the saved source criterion, exact exercise and frozen answer. Keep its result separate from the ordinary grade. Missing or invalid optional evidence leaves ordinary grading available. The claimed submission may resolve its accepted finding in the owner-locked review transaction when its grounded result addresses the criterion at normal demand. An eased success keeps a normal-demand retry due. See [Finding-specific practice](../../docs/decisions/finding-specific-practice.md).

Protected-practice P-C preserves v1 response policy and original clocks.
New enrolled responses use v2 per-kind requests; all-eased comfort retains
earned retention and active drill intent without granting either. Review
and judge contexts do not read practice requests or adjustments. The
user-locked mode decision validates all durable state before writes. See
`docs/decisions/protected-practice-opportunities.md`.

Basic adaptation reads `DailyResponse#assessed_sections`; valid partial
answers act immediately, while malformed or missing grades act nowhere.
Completion waits only for answered active sections, unlike UI walkthrough
completeness. The locked `ResponseReview` merge counts a session only on its
first assessed-core-answer transition, excluding supplementary bug hunts.
The model guards countdown with the same subset. Enrolled users replace
their least-favourable daily contribution at its first application position,
retaining later operations and clocks. Untouched users retain per-batch
orchestration with no reconciliation state while initiation is off; the
shared projection still filters retired tags and uses per-section buckets.
Locked validation occurs after the provider call: corrupt state can reject
storage and repeated retries can incur further calls until repaired.
The legacy-prefix limitation, receipt
and suffix formats live in `docs/decisions/daily-mastery-reconciliation.md`.

Each entry states what a change must not break. An entry that names a
`docs/decisions/` doc has its full reasoning, measurements and history there;
read it before changing that area.

- **Grading rubric** (`docs/decisions/grading-rubric.md`):
  `ReviewPrompt::RATING_RUBRIC` is the one definition of the four review ratings,
  graded against the section's `pitched_at` rung; `eased` is never passed to
  the grader. Grading and walkthroughs use the same kind-owned composed
  difficulty definition as generation, with the stored section as context
  (`docs/decisions/kind-difficulty-expectations.md`). The actual-problem
  rule wins over a harder pitched description; #718 changes neither
  `RUBRIC_VERSION` nor historical eligibility.
  Per-kind grading notes name the main point and never restate the
  levels. What `improved_code` should hold is the kind's
  `.improved_code_instruction`, which both the graded prompt and the
  walkthrough read, never a grading note (#642). Parsons' rating comes from
  its `fixed_rating` hook, and `.rating_fixed?` says which kinds override
  it (a spec checks each kind's answer against the override). `RubricCheck` never rewrites a rating: it logs
  agreement, and its gap list also decides whether the short version shows
  pitfalls. Workload grade/effort/overload and
  `LevelSuggestion` require `RUBRIC_VERSION`-stamped reviews; basic core
  completion and recovery ratings do not.
  `ConceptMastery` and `RungLedger` read all history on purpose, except
  sections whose kind says they are not mastery evidence
  (`DailyResponse#mastery_evidence?`: a `bug_hunt` section, which still
  counts as an exposure but not adaptation evidence;
  `docs/decisions/bug-hunt.md`). A `bug_hunt` section's grading note judges
  against its goal line.
- **Unanswered sections are reviewed, not graded** (`docs/decisions/grading-rubric.md`):
  `ReviewPrompt.for_section` gives an unanswered section the walkthrough
  prompt, choosing on `DailyResponse#answered?` as a value. It stores no
  rating and no rubric stamp, `ai_rating_for` is nil for it, and
  `ReviewHelper#review_field_label` heads its "missed" list "What a good
  answer covers". `ReviewHelper#review_badge` shows "Skipped" in place of the
  grade badge. A short answer is an answer and is graded. `RUBRIC_VERSION` is
  unchanged.
- **Review prose judge** (`docs/decisions/review-prose-judge.md`): An optional
  second pass that may reword a graded review's prose fields for plain
  language or length (`AiService#judge_review_prose`); it is never shown the
  answer, problem or grading note. `ReviewProseVerdict.parse` is the boundary:
  a list field must cite every original entry once, in order. `graded_prose`
  is server-owned. Any failure returns the grade unchanged, and it runs on
  Claude only. The call is `single_attempt: true`, and
  `DailyResponse::REVIEW_CLAIM_STALE_AFTER` (12 minutes) covers it, so the
  claim outlasts the grading chain. The switch (`REVIEW_PROSE_JUDGE`) is on;
  any change to its prompt or route must re-pass the doc's activation gate.
- **Glossary terms in a review**: the review partial renders its prose fields,
  the difficulty reason and saved alternate explanations through
  `glossary_wrap`, and `ResponsesController#explain_differently` returns a new
  explanation as escaped, glossary-wrapped `alternate_html` beside the plain
  `alternate` it saves. The improved code and follow-up turns stay plain.
- **Post-hoc difficulty rating**
  (`docs/decisions/post-hoc-difficulty-rating.md`): A reviewed section shows
  how hard the problem was (`DailyResponse::DIFFICULTY_LEVELS`), kept disjoint
  from the grade vocabulary. `AiService#assess_difficulty` takes no response,
  answers, ratings or history, so it can never read out `ConceptMastery` tier.
  Any failure is swallowed so it never costs the review, and the result is
  display-only.
- **The concept's short version in the review**
  (`docs/decisions/first-exposure-teaching-in-the-review.md`):
  `ReviewShortVersion#offered?` is the one rule: a tagged, non-`"other"`
  concept on its first exposure (its `#key` counted once in `ConceptExposureIndex`) or
  with a `beginner` or `developing` grade, on the first qualifying section
  that carries the concept. It reads the exposure count and the section's
  own rating and review, never `ConceptMastery` (a convention spec scans
  for it). Pitfalls show when any section sharing the concept has an
  essential gap (`#pitfalls?`). The partial renders only what
  `ReviewHelper#review_short_version` returns: closed, after the review
  fields, only when the concept has a reference row; the review email
  leaves it out. Read the grader's original feedback through
  `ReviewProseVerdict.as_graded`. For claim identity use
  `ReviewProseVerdict.original_missed_slots`, which preserves positions
  before blank entries are removed. The objection form quotes those original
  missed points and each saved objection displays its recorded claim.
- **The approach paragraph** (`docs/decisions/the-approach-paragraph.md`):
  only when `ReviewApproachParagraph.enabled?` (`REVIEW_APPROACH_PARAGRAPH`
  exactly `"1"`), `next_step` asks for how an experienced engineer would start
  and where the answer followed that start, then one thing to study. It adds
  no review field and no key. With the switch off, the review prompt is byte
  for byte today's: a spec compares it with the recorded snapshots, and after
  a recording run `git diff` must show no existing `review__*` file changed.
  `ReviewPrompt` takes the switch as `approach:` and never reads the
  environment, and the grader never draws on `SectionKindGuide`.
- **The reason in each miss** (`docs/code-notes/app/prompts/review_prompt.md`):
  a trial, only when `ReviewMissReason.enabled?` (`REVIEW_MISS_REASON`
  exactly `"1"`). A graded section of a kind whose `.miss_reason` is present
  gets `ReviewPrompt::MISS_REASON`, finished with that reason, on the line
  right after its grading note; the walkthrough never gets it. Only
  `challenge`, `architecture`, `pattern`, `ambiguity_hunt` and
  `pseudocode_to_code` opt in; `.miss_reason` is nil by
  default, so shared code never branches on kind. The reason stays inside
  the entry it explains, so `essential_gaps` positions hold. It adds no
  field, key or label, and changes neither `RUBRIC_VERSION`, the prose
  judge, the entry rules nor any grading note. No reason may ask for or
  assume an answer key the grader isn't shown: `architecture`'s forbids
  "didn't pick option X", `pattern`'s forbids "isn't the named pattern",
  `ambiguity_hunt`'s gives a reason only for a planted ambiguity they missed,
  and `pseudocode_to_code`'s ties the reason to the plan, never the translated
  code's syntax. A Guided Pattern's keyed option is the sample design's
  choice, never the only right one, and its reason keeps the same rule. No grader reads `answer_key.missable_requirements`.
  With the switch off the prompt is byte for byte today's, pinned as for
  the approach paragraph. `ReviewPrompt` takes it as `why:`.

- **Review takeaway** ([decision and trial checklist](../../docs/decisions/review-takeaway.md)):
  `REVIEW_TAKEAWAY=1` lets the shared web review show one intact essential
  miss from a submitted, current-rubric section when its original gap
  position and displayed prose agree. The takeaway and follow-up stay
  visible while Full review is folded. The switch affects rendering only.

A finding links at most one teaching resource, `FindingResource`'s pick: a concept page counts only once the learner has written it, and never when any short version on that review shows it. Only a formal objection, never a follow-up, holds a finding back, in pages, planning and recall. See [Targeted teaching](../../docs/decisions/targeted-teaching.md).

Show the original graded wording and position when accepting objections on
Today or History. Preserve each explanation and the original assessment.
Keep the disputed claim out of new targeted practice. A later exercise
can establish its own evidence. See [Review objections](../../docs/decisions/review-objections.md).

Debugging gets one grade per section. Its review context gives each frozen
stage the evidence visible when it was answered and marks a stage never
reached ungraded; the grading note credits discriminating observations and
qualified diagnoses and never a guessed cause. Only grading and the
Debugging judge see the case key. The context carries a "Support: Guided"
or "Support: Independent" line. A finding-target Debugging section is judged
by the Debugging judge first, then the finding judge, and its answer quote
is taken from the joined stage answers (`Stage N`). See
[System Design and Debugging](../../docs/decisions/system-design-and-debugging.md#grading).

The finding result names the help used in one sentence
(`FindingPracticesHelper#finding_aids_line`), never "on your own". A recorded
row with no help for the section shows nothing, and a row with no record says
"Coding Gym didn't record the help used for this answer." `FindingReviewEvidence.for` carries the aids for display;
`effect` and `record!` ignore them, so help used never changes whether a
finding resolves (D1, `section_aids_isolation_spec`). See
[Targeted teaching](../../docs/decisions/targeted-teaching.md).

Retention and transfer are optional stronger evidence, never upward-offer gates.
Unsupported labels are deliberately withheld; do not manufacture them from
elapsed time, concept tags or artifact freshness. Historical disputes qualify
source context without rewriting assessments or achievements. See
`docs/decisions/advancement-evidence-standards.md`.
