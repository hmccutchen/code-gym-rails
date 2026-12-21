# DailyPlan::CodeReviewFormat

`app/models/daily_plan/code_review_format.rb` answers one question for
`DailyPlan.for`: which Code Review format does a plan with these kinds carry?
The format is the plan's `code_review_mode`, `code_review_source`,
`code_review_files`, `pr_review_target` and `variant_resolved`.

## The order

1. A type requested through Add, for the requested kind.
2. A planted Code Review finding, unless a type was requested through Add.
   The finding gets `CodeReview.finding_host_fields`: one application code file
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

## Asked twice

- Before selection, `#mode` gives the mode the hosts use. Without an Add
  request, `#mode(finding_kind: "code_review")` is the host mode, so
  neither a standing schema review nor a rolled one narrows the vocabulary
  a Code Review finding is checked against.
- Once the final kinds are known, `#for(kinds, finding_kind:)` gives the
  plan's fields, on both exits of `.for`: the plan built after the first
  selection, and the plan the finding block builds after re-selection. The
  finding block passes the finding's kind only on the pass that plants it.

`FindingOpportunity` asks `#for([kind], finding_kind: kind.key)` for each
candidate, so a candidate's eligibility is checked in the format the
finding would be planned with. It uses the resolved candidate only for
that check, so neither a standing type nor the automatic roll is
overwritten with the host format on a day whose finding was checked but
not planted (`docs/code-notes/app/models/daily_plan/finding_opportunity.md`).

## The day the finding is planted

The chosen or rolled format gives way only on the day the finding is
planted. For a standing type that is the owner's rule of 2026-12-10; for
the automatic roll, the owner's decision of 2026-12-21 (CG-07.3) that
Automatic gets the same treatment, so a finding no longer waits for a day
whose roll happens to be one application code file with no excerpt and no
PR Review. `#gives_way?(finding_kind)` says whether it would: a Code Review
finding and no type requested through Add. Add never reaches it anyway,
since `FindingOpportunity.due?` is false for a requested kind, so the
`requested?` guard only keeps the answer true to its name.

`FindingOpportunity` first re-selects with the finding in the day's own
format, the standing type or the automatic roll, with hosts built for that
format. When that turn is maintenance (a retention check or a drill on
Code Review), it keeps that format and marks `finding_maintenance`, so the
assignment always fits the hosts of the format the plan carries; a
standing schema review's turn stays on data-modeling concepts, and a
rolled test file's turn stays a test file. Otherwise it re-selects once
more in the host format with the maintenance treated as spent, and plants
the finding there. Reaching that second pass means the day's format had no
maintenance turn to give, either because Code Review owed none or because
its hosts could not tag the owed check; the check stays owed for a later
Code Review day. The rule is the same for a standing type and the
automatic roll: a rolled schema review, like a standing one, serves an
owed check on a data-modeling concept first, and plants the finding over
an owed memoization check (`docs/decisions/multi-file-code-review.md`,
"Every level"). `spec/models/finding_schedule_spec.rb` holds both in one
table. For a finding on another kind, the first pass is the only
one, with the same hosts and format as before.

A roll that could already host the finding ends in the same plan as
before: the host format's hosts are the rolled hosts, the second pass
picks the same kind and the same finding assignment, and the plan carries
the same three fields. The one difference is that no PR Review target is
rolled for the planted section, since the host format is already
resolved; before, a PR Review roll there made the finding wait.

## What an automatic learner sees

With no chosen type the object rolls the mode once (`#mode`, at the same
point `.for` rolled it before) and builds the automatic fields once,
memoized, so the same fields come back for every kind list and for every
call that is not planting a Code Review finding. The hosts are keyed by
mode as well as gotcha and featured concept, so the host-format hosts a
Code Review finding is checked against are built once beside the rolled
ones. On a day with no Code Review finding planted, the plan carries the
rolled format and is resolved at draft time as it always was.

## Only Code Review

`KIND` is `ExerciseSection::CodeReview`, the one kind with standing types
other than support modes; a spec fails if a second kind gains any, since
this object would then need to look the owner up. A standing Guided or
Independent choice is read by `DailyPlan::SupportMode.standing`, not here.
