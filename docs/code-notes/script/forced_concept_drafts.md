# script/forced_concept_drafts.rb

## `.todays_plan`

The plan every measurement script drafts from (`KeySampleDrafts`, and
`ModelComparison`'s concept drafts). It plans in the user's zone, as the
generation jobs do (#704). It once passed `weekend: false` so a Saturday or
Sunday run never got a bug-hunt plan, which would also leave the trap's
concept out of every other kind; since weekends roll the weekday modes
(2026-12-09), every day plans that way without asking. It carries this week's stored featured concept, read
without `FeaturedConcept.for`, so a run writes no featured row.
