# app/models/section_demand.rb

`SectionDemand` is the one rule for whether a delivered section was
normal-demand, unassisted work, which decides whether it counts as evidence
of what the learner can do alone.

- `.reduced?` is true for an eased section (`eased == true`, stamped when the
  section was offered at a reduced tier) or a guided one
  (`ExerciseSection::SupportModes.guided?`).
- `.normal?` is a known `pitched_at` rung and not reduced.

Every reader that used to test `eased` reads this module instead:
`RungLedger`, `ReviewedSectionResults` (so `LevelSuggestion` and the
competency gate), `ConceptMastery::DailyEvidence`, `PracticeEvidence` and
`FindingReviewEvidence`. Some names stay as they were to avoid churn while
now meaning reduced demand: `ReviewedSectionResults::Result#eased`, its
`include_eased:` keyword, and the `eased` key `DailyEvidence` writes into a
policy-2 reconciliation entry.

## Why two methods

Some readers never required a rung stamp: `DailyEvidence` records `eased`
for every section, and `PracticeEvidence` reads struggle from any reviewed
section. Giving them `.normal?` would change their answer for older sections
written before `pitched_at` existed. They read `.reduced?`, and the readers
that already required a known rung read `.normal?`. The rule about what
lowers demand is stated once, in `.reduced?`.

`spec/models/section_demand_spec.rb` checks both methods against the old
`eased` tests on every stamp shape ingest has written, so nothing changes
until a section is guided.
