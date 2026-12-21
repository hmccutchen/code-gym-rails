# DailyPlan::FindingOpportunity

`app/models/daily_plan/finding_opportunity.rb` takes the plan `DailyPlan.for`
built and decides whether today plants a scheduled finding, serves one owed
maintenance turn first, or stays the ordinary plan.
`docs/decisions/finding-specific-practice.md` has the rules it follows, and
`docs/code-notes/app/models/daily_plan/code_review_format.md` says which
Code Review format each pass is planned in.

## Checking a candidate

`#eligible?` builds each candidate's plan in the format the finding would
be planted in (`CodeReviewFormat#for([kind], finding_kind:)`), resolves it
through `Result#select_delivery_variant` and asks the kind's
`.finding_host?`. A candidate its variant can't host is skipped at planning
time, before the plan carries a `finding_source`.

The resolved plan is used only for that check and then dropped. The plan
`#select` returns is the one `DailyPlan.for` built, and the draft resolves
it as on any other day. A planted Code Review finding needs nothing more:
its host format is already resolved, so no PR Review roll happens at draft
time. Until 2026-12-21 the checked variant was kept and copied onto the
returned plan. Once the host format came resolved, that copy changed
nothing for Code Review, and for other kinds it only set
`variant_resolved`, so it was removed.
