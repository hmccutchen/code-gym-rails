# DailyPlan::FindingOpportunity

`app/models/daily_plan/finding_opportunity.rb` takes the plan `DailyPlan.for`
built and decides whether today plants a scheduled finding, serves one owed
maintenance turn first, or stays the ordinary plan.
`docs/decisions/finding-specific-practice.md` has the rules it follows, and
`docs/code-notes/app/models/daily_plan/code_review_format.md` says which
Code Review format each pass is planned in.

## The checked variant

`#eligible?` checks each candidate on a plan in the format the finding
would be planned with (`CodeReviewFormat#for([kind], finding_kind:)`),
resolved through `Result#select_delivery_variant`, and keeps that
variant per kind. `#resolved_variant` copies it onto the plan it returns,
so a planted finding ships in exactly the variant that was checked, with
no second PR Review roll at draft time.

It copies the variant only onto a plan that carries the same format fields
the variant was checked in. Since 2026-12-21 an automatic learner's Code
Review finding is checked in the host format (one application code file,
no excerpt) while the ordinary return and both maintenance returns carry
the day's roll. Copying the checked variant onto those plans would turn
every automatic Code Review day with a finding due into the host format,
and ordinary rotation would quietly stop. A plan whose format differs is
left unresolved, and the draft resolves it as on any other day.
`spec/models/finding_schedule_spec.rb` holds this with an automatic test
file roll that owes a maintenance turn.
