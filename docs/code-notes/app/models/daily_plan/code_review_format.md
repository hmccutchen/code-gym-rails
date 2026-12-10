# DailyPlan::CodeReviewFormat

`app/models/daily_plan/code_review_format.rb` answers one question for
`DailyPlan.for`: which Code Review format does a plan with these kinds carry?
The format is the plan's `code_review_mode`, `code_review_source`,
`code_review_files`, `pr_review_target` and `variant_resolved`.

## The order

1. A type requested through Add, for the requested kind.
2. A planted Code Review finding, when the learner has a standing type. The
   finding gets `CodeReview.finding_host_fields`: one application code file
   with no `RealSource` excerpt, already resolved, which is the format
   `CodeReview.finding_host?` accepts. The fields live on `CodeReview` beside
   that check so the two cannot disagree.
3. The standing type from the captured settings, when it fits the day's
   language and level.
4. The automatic roll: `DailyPlan.code_review_format` on the rolled mode.

A chosen format (1 or 3) applies only when the plan's kinds hold the kind
that owns it. Any other plan carries the automatic format. This is the fix
for a standing PR Review reaching a day whose kind was not Code Review,
where `ExerciseDraft.validate_variant_plan!` refused the plan. The rule
covers every chosen format, so there is no branch for PR Review alone.

Every answer is a complete set of the five fields (`UNSET` fills the last
two), because `DailyPlan.for` applies the format to a plan that may already
carry another one, in the finding block.

## Asked twice

- Before selection, `#mode` gives the mode the hosts use. With a standing
  type, `#mode(finding_kind: "code_review")` is the host mode, so a
  standing schema review does not narrow the vocabulary a Code Review
  finding is checked against.
- Once the final kinds are known, `#for(kinds, finding_kind:)` gives the
  plan's fields, on both exits of `.for`: the plan built after the first
  selection, and the plan the finding block builds after re-selection.

`FindingOpportunity` asks `#for([kind], finding_kind: kind.key)` for each
candidate, so a candidate's eligibility is checked in the format the
finding would be planned with. Its `resolved_variant` leaves an already
resolved plan alone, so a standing type is not overwritten on a day whose
finding was checked but not planted.

## What an automatic learner sees

Nothing changes. With no chosen type the object rolls the mode once
(`#mode`, at the same point `.for` rolled it before) and builds the
automatic fields once, memoized, so the same fields come back for every
kind list and every finding. The hosts are keyed by mode as well as
gotcha and featured concept, and the mode is the same rolled one in every
call, so `.for` builds the same hosts it did before. `FindingOpportunity`
evaluates each candidate on a plan with those same fields, through
`Result#select_delivery_variant`, which for an unresolved plan is the
kind-by-kind selection it called before. A Code Review finding therefore
still waits for a day whose roll can host it.

## Only Code Review

`KIND` is `ExerciseSection::CodeReview`, the one kind with standing types;
a spec fails if a second kind gains any, since this object would then need
to look the owner up.
