# script/model_comparison.rb

## `ModelComparison`

The script writes no `ApiUsage` rows. A row would charge a teammate's usage history for a comparison they never ran.

## `CANDIDATES`

The `review_calibration` candidate is the production grading route, so a run measures the rubric as deployed.

## `#fixture_cost`

Costs come from `ClaudeService::PRICE_PER_MILLION`, the same rates each usage row is priced from, so the script and the app can't disagree on a price. A candidate model with no price there raises rather than printing $0.

## `ProseResult`

A result is kept whole, failures included, so a model's summary counts every input and all of its waiting time.

## `#judge`

When one section fails, its error is printed in its place, so a single bad section never loses the rest of a candidate's output.

The draft it judges runs on the `generate_exercise` profile's read timeout (300 seconds), as production's does. It used a 90-second "blocking" timeout until #706, so a hung draft now takes longer to give up.

## `#judge_fixtures`

It takes no `user_id`: each fixture carries its own rung and lock, and the fixture user is never persisted.

## `#review_prose`

When the live judge already edited a stored review, the comparison starts from the grader's original prose under `graded_prose`.

## `#with_fixed_plan`

`DailyPlan.for` rolls at random, so the block holds it to one plan and every
candidate gets the same request. It also holds `FeaturedConcept.for` to `nil`.
`ExerciseDraft.call` asks for the week's featured concept before it plans,
and `FeaturedConcept.for` can insert, update or delete the user's weekly row,
so a comparison run against a real user would otherwise change it.

The plan itself is `#comparison_plan`: the day's plan in the user's zone,
with no featured concept, so a run on any day sends the same kind of
request as earlier recorded runs (#704). Every day rolls the same modes
since the weekend bug hunt was retired (2026-12-09), so it no longer passes
`weekend: false`. `generate` also pins one
file, as the single-stage path it used to call did; `judge` keeps the files
roll, as before.
The plan is also marked `variant_resolved`, so `ExerciseDraft.call` does not
roll the PR Review selection again for each candidate. PR Review opens at
every level, so without the mark one model could get a PR Review request and
the other a plain code review.
Both methods are put back when the block ends, even if it raises.

## `#judge_concept`

Drafts are planned in the user's own time zone, the way `GenerateDailyExercisesJob` plans them.

## `#concept_judgment`

The judge sees each draft as locked, as the draft was, so it measures against exactly the rung the draft was written to.

## `#fixture_row`

A provider failure becomes an error row. One timeout neither ends the run nor counts as invalid output.

## `JUDGE_SHAPE_PROVIDERS`

OpenAI's judge route runs with a 4,000-token reasoning allowance here, in place of production's 25,000. The run checks whether replies carry the verdict's shape, and a lower cap keeps 14 calls cheap while a reply that hits it still shows up as `truncated`. The other providers run their production route unchanged. The reasoning is in `docs/answer-key-trust-spec-2026-10-22.md`, under "Acceptance before stage 1 merges".

## `#judge_shape`

It prints counts and `JudgeVerdict::Invalid` messages only. That class's messages name a missing or unknown value and never the pick, and other errors print as their class name, since a provider's message can quote the reply.

## `#pinned_service`

The pinned service answers `judges_review_prose?` with false, so a run measures the grader alone whatever the deployment's `REVIEW_PROSE_JUDGE` switch says.

## `#judge_prose_input`

Time and tokens are recorded on failure too, so a model that keeps timing out cannot look fast.

## `#print_prose_result`

It prints review text on purpose. A person reads it in a terminal, and it never reaches application logs.

## `#print_prose_extremes`

The review prose judge's activation gate checks single replies against `REVIEW_JUDGE_MAX_TOKENS` and `REVIEW_JUDGE_READ_TIMEOUT`, and totals hide the worst single reply, so this prints the largest and slowest.

## `#calibration_row`

Each answer is `[label, expected ratings, run]`. The first three are the quality ladder, in order.

## `#review_heading`

A real review translates pseudocode before grading. This script writes nothing, so an untranslated plan is graded as written, and the heading says so.

## `#review_stability`

Grades an exported baseline several times per section and hands the ratings to `ReviewStability`; `docs/code-notes/script/review_stability.md` has the details. It grades through `#grade_result`, which `#graded_review` also calls, so the stability run, `#review` and `#review_calibration` send the same request. It runs on unsaved records from `ReviewBaselineExport.entries`, inside a read-only transaction.
