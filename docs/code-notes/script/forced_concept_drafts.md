# script/forced_concept_drafts.rb

## `.todays_plan`

The plan every measurement script drafts from (`KeySampleDrafts`, and
`ModelComparison`'s concept drafts). It plans in the user's zone, as the
generation jobs do (#704). It once passed `weekend: false` so a Saturday or
Sunday run never got a bug-hunt plan, which would also leave the trap's
concept out of every other kind; since weekends roll the weekday modes
(2026-12-09), every day plans that way without asking. It carries this week's stored featured concept, read
without `FeaturedConcept.for`, so a run writes no featured row.

`schedule:` hands `DailyPlan.for` an inactive schedule context holding the
keys given, such as an Add's `requested_kind` and `requested_variant`, so a
script plans a chosen format the way production does. The context's
`active`, `note`, `replacing_id` and `date` (today in the user's zone) are
filled in, which keeps practice scheduling and findings out of the plan.
