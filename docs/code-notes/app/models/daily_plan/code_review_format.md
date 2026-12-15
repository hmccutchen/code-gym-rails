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

Every answer is a complete set of the six fields (`UNSET` fills the last
three), because `DailyPlan.for` applies the format to a plan that may already
carry another one, in the finding block.

A variant requested for another kind (a Guided or Independent System Design
or Debugging variant) is not a Code Review type. The format keeps the
planned Code Review fields, the standing choice included, and merges the
variant's own fields (`requested_support_modes`) into them for a plan that
holds that kind. It never asks such a variant for a Code Review mode, and
it does not decide the support mode: `DailyPlan::SupportMode` does, with the
request as its first input.

The boundary between a format and a support variant is
`CodeReview.format_variant?`, which reads `CodeReview.format_variants`
(the five review types and Bug Hunt). Only a variant in that list is ever
read as a format, from Add or from Setup. Any other variant requested for
Code Review itself, such as a future Guided or Independent Code Review
variant, is carried like a variant for another kind: its fields merge into
the planned format, and the format stays the standing type or the roll.
Before this check, such a variant raised a `KeyError` on
`code_review_mode`. CG-03.4 slice A added it ahead of Guided Code Review;
see
[Guided Code Review](../../../../decisions/system-design-and-debugging.md#guided-code-review-cg-034).

## Asked twice

- Before selection, `#mode` gives the mode the hosts use. With a standing
  type, `#mode(finding_kind: "code_review")` is the host mode, so a
  standing schema review does not narrow the vocabulary a Code Review
  finding is checked against.
- Once the final kinds are known, `#for(kinds, finding_kind:)` gives the
  plan's fields, on both exits of `.for`: the plan built after the first
  selection, and the plan the finding block builds after re-selection. The
  finding block passes the finding's kind only on the pass that plants it.

`FindingOpportunity` asks `#for([kind], finding_kind: kind.key)` for each
candidate, so a candidate's eligibility is checked in the format the
finding would be planned with. Its `resolved_variant` leaves an already
resolved plan alone, so a standing type is not overwritten on a day whose
finding was checked but not planted.

## The day the finding is planted

The standing type gives way only on the day the finding is planted
(the owner's rule of 2026-12-10). `#gives_way?(finding_kind)` says whether
it would: a standing type and a Code Review finding. `FindingOpportunity`
first re-selects with the finding in the standing format, with hosts
built for that format. When that turn is maintenance (a retention check or
a drill on Code Review), it keeps the standing format and marks
`finding_maintenance`, so the assignment always fits the hosts of the
format the plan carries; a standing schema review's turn stays on
data-modeling concepts. Otherwise, when `#gives_way?` holds, it re-selects
once more in the host format with the maintenance treated as spent, and
plants the finding there. Reaching that second pass means the standing
format had no maintenance turn to give, either because Code Review owed
none or because its hosts could not tag the owed check (a standing schema
review and a check on a concept outside data modeling); the check stays
owed for a later Code Review day. Without a standing type, or for a
finding on another kind, the first pass is the only one, with the same
hosts and format the single pass used before, so nothing changes there.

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

`KIND` is `ExerciseSection::CodeReview`, the one kind with standing types
other than support modes; a spec fails if a second kind gains any, since
this object would then need to look the owner up. A standing Guided or
Independent choice is read by `DailyPlan::SupportMode.standing`, not here.
