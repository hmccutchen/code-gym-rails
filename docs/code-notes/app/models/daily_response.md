# app/models/daily_response.rb

## `MAX_ALTERNATES_PER_SECTION`

The cap is enforced on the server as well as in the view. Hiding the button does not stop a crafted request.

## `#alternates_left`, `#follow_ups_left` and `#follow_up_turns`

These are the one statement of each per-section cap and of a section's
follow-up thread. The review partial, `ResponsesController` and the append
methods below all read them.

`#follow_up_turns` filters and sorts the loaded `review_follow_ups` in Ruby
and never queries, so `/history`, which preloads the association, renders
every entry's thread and cap from one query. It sorts by `created_at`, then
`id`, because an exchange's two turns can share a timestamp, and without the
`id` an answer could render before its question.

## `#append_alternate!` and `#append_follow_up!`

Each takes the row lock, reads what is left in the section again and either
appends or writes nothing. It returns how many are left after the append, or
`:capped` when another request filled the cap while the provider call ran.
The caller's own count before the call is read outside the lock, so it can be
stale, and only this check keeps concurrent requests under the cap.
`#append_follow_up!` writes the question and the answer under the same lock,
so no question is stored without its answer.

## `AI_REVIEW_FIELDS`

`shared/_ai_review` and `ReviewMailer` both read this list. `next_step` is not a list field because it is meant to name one thing to study.

## `.ai_review_label`

A prompt passes `locale: :en`, so text sent to a provider never follows the request's locale.

## `#review_provider_key`

The provider that wrote the review, or the user's current provider for a review stored without one. `ReviewHelper#review_provider_label` names it on the page (#588).

## `.answered_kinds_for`

The kinds a user has answered on a submitted day, read from `section_ratings`
keys. Submitting slices the ratings to `answered_sections`, and the submit
gate requires every answered section to be rated, so on a submitted row the
rating keys are exactly the answered sections. That reads the answered
authority back without loading each exercise. Rows submitted before the slice
(commit `76a7d5e`, 2026-10-10) can still carry a rating on a skipped section,
which makes that kind count as answered early. The only reader is the answer
form's "About" disclosure, which then hides a little sooner; that cost is
accepted. The union runs in SQL, so the read returns at most one row per kind
however many days have been submitted.

A change to the rating slice in `ResponsesController#assign_draft_response`
(`section_ratings.slice(*@response.answered_sections)`) changes what this
method means, so check this reader with it.

## `.review_points`

Older reviews stored a single string instead of a list, so a non-array value is wrapped. This is a class method because mailer views don't include helpers.

## `REVIEW_CLAIM_STALE_AFTER`

The value is a literal rather than derived from the review chain's timeouts, because deriving it would couple load order between this model and `AiService`. `ai_service_spec` checks that it outlasts the longest review chain.

## `#matches_visible_draft?`

The readiness check compares the complete visible draft for the active
sections with saved state. It reuses answer normalization so scaffold-only
text and an empty saved answer compare equal. An explicit null rating
compares equal to an absent saved rating. Missing answers and invalid input
cannot confirm the form. The check compares content because scope and
manifest identify the set and its structure, while the draft token is a
digest with no ordering between different values.

## `#assign_draft_ratings` and `.draft_rating_value?`

The one statement of how a draft save changes ratings (#872), moved out of
`ResponsesController#assign_draft_response`. Only the set's active sections
are read. A self rating sets its section, an explicit `nil` clears it, a
missing key keeps what is stored, and any other value is ignored rather than
read as a clear. A row already stored as submitted keeps its ratings: the
check reads `submitted_at_in_database`, because the submitting save assigns
`submitted_at` before its ratings and must still accept them. The controller
calls it under the response row lock, so the lock that guarded the old code
still guards it, and converts the permitted params to a plain Hash before
the call, so the model never handles `ActionController::Parameters`.
`.draft_rating_value?` is shared with
`#matches_visible_draft?`, so the save and the readiness check accept the
same values.

## `#replace_blocker`

What stops start over and regeneration from destroying this response. A
stored review has already moved `ConceptMastery`, which nothing can undo. A
fresh review claim blocks too, since `#review` holds no lock during the
provider call. A stale claim does not block, because the claim is treated as
abandoned. Its provider call may still be running; if it finishes, it finds
the claim gone and writes nothing (`ResponsesController#store_review`).

## `#merge_pseudocode_round!`

Nil values are dropped from the merged round. That lets a caller clear a claim in the same merge that records its result.

## `#pseudocode_critique_claimed?`

It reuses `REVIEW_CLAIM_STALE_AFTER` on purpose: both checks ask whether a paid provider call may still be running.

## `#claim_pseudocode_critique!`

Claims the round before the provider call, so the once-per-section cap on a
paid call also bounds the spend. It returns `[token, nil]`, or `[nil,
refusal]`: `:stale` when the exercise's draft scope no longer matches the
page's or the response is gone, `:already_checked` when the round is
critiqued and `:check_running` while a fresh claim is in flight. The last two
name the locale keys the controller shows. It takes the locks through
`DailyExercise#with_response_locked` (user, exercise, response), so the
scope is read from the locked exercise row and a regeneration or start over
cannot land between the check and the claim.

This claim doesn't use `Claimable`, because it is a key inside the
`pseudocode_rounds` JSON column, one per section, and `Claimable` takes a
claim with one conditional `UPDATE` on a column. It keeps the same rules
under the row lock instead: the token is the timestamp written, at
microsecond precision, and only the caller holding it may write or release.

## `#record_pseudocode_critique!` and `#release_pseudocode_critique!`

Both check the token under the row lock first. A call that outran the stale
window may find its claim taken over. Writing or clearing then would wipe the
newer call's claim and let a third paid call start while the second is still
running. Recording the result also releases the claim, so the two can never
disagree. A release after a handled provider failure hands the round back, so
the engineer can retry without waiting out the stale window.

## `#completeness`

The zero guard matters: a payload with no Hash sections has no section keys, and dividing by zero gives NaN, which `#round` raises on.

## `#improved_code_visible?`

Improved code is revealed only from a concept's second exposure onward. A section tagged blank or `"other"` is not gated: `ConceptExposureIndex#count_for` returns nil for it, and nil reads as visible.

## `.reviewed` and `.section_reviewed_condition`

These state `#reviewed?` and `#section_reviewed?` in SQL, for queries that
can't load each response. `.reviewed` is `ai_review` neither NULL nor `{}`.
`ResponseReview` only ever writes a Hash, so that matches `ai_review.present?`
for every value the column holds. `CompetencyGate::Evidence` uses it as a coarse filter only.
`.section_reviewed_condition(section)`
takes an Arel node for the section key and tests
`jsonb_typeof(ai_review -> section) = 'object'`, which is what
`#section_reviewed?`'s `is_a?(Hash)` reads. `JudgeSolve.readable` uses it, and
`judge_solve_spec` compares the two across response states.

## `.with_ai_ratings_only`

Loads the given columns with `ai_review` cut down to each
section's `AI_RATING_FIELD`, the one field `#ai_rating_for` reads. A caller
that reads any other part of the review can't use it: difficulty, prose and
rubric checks come back missing. `#reviewed?` and `#section_reviewed?` still
answer as they would on the stored review, since an object section stays an
object, even when it had no rating. A review or section that isn't an object
passes through as stored, so assessment readers can reject it. The
rows are read-only, so a trimmed review is never saved over the stored one.
`RungLedger.for` uses it (#518), and `daily_response_ai_ratings_only_spec`
compares it with the stored column across those shapes.

## `#ai_rating_for`

It returns nil for an unanswered section or malformed review object.
Display reads stay independent of submission. Adaptation reads
`#assessed_sections`, which requires submission, readable structural
containers, an active answered section and a grade in the canonical rank.
It requires no self-rating, concept tag, rubric, rung or easing flag;
stricter consumers own those checks. `#self_rating_for` exposes only
recognized self-ratings, treating malformed historical values as absent.

## `#completion_evidence?`

Every answered active section must be assessed, and at least one must be
answered. Skips need no grade or walkthrough, so this may be true while
`#fully_reviewed?` is false. Neither predicate is memoized: the locked review
writer must see the before-merge and after-merge states on the same instance.
Review rendering, replacement protection and missing-section retries keep
their existing review-presence predicates.

An explicit `sections:` argument intersects the selected active subset.
Workload and generation pass the exercise-owned adaptation keys, so a
pending or skipped supplementary bug cannot change core completion.
`assessed_adaptation_sections` intersects that subset with basic assessment;
the review writer uses it for the first-core-session transition.

## `.rated_in`

A coarse prefilter for `AdaptationHistory.each(graded_in:)`. It keeps a day
when the review gives one of the kinds a rating from
`ConceptMastery::AI_RATING_RANK`, and does not check that the section was
answered, so it keeps every day `#assessed_sections` could count and a few
it would not. `#assessed_sections` still decides each loaded day.
`spec/models/daily_response_rated_in_spec.rb` holds that superset for every
section kind and each malformed review shape (#861).
