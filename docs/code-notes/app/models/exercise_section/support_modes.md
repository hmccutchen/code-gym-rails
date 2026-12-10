# app/models/exercise_section/support_modes.rb

The two support modes from CG-01: Guided (the exercise breaks the task into
parts) and Independent (the learner decides how to approach it).

- **Variant objects.** Each mode is a variant with the same shape as Code
  Review's types: `key`, `eligible_context?`, `plan_fields` and
  `delivered?`. The keys (`system_design_guided` and so on) are unique across
  every kind, and the `exercise_additions_requested_variant` check accepts
  each only with its own kind.
- **The plan names the mode, the section records it.** `plan_fields`
  returns `support_modes: { kind_key => mode }`. `ProblemSetIngest` stamps
  `support_mode` on that kind's section and strips any provider copy, since
  it is one of `SERVER_STAMPS`. It refuses a plan that names a mode for a
  kind whose `support_variants` hold no such mode, so a guided stamp only
  ever lands on a kind whose `#mastery_evidence?` keeps it out of mastery. The format label alone proves nothing: the
  stamp is what was delivered.
- **Evidence.** `.guided?` reads the stamp. `SectionDemand` counts a guided
  section as reduced demand, and `#mastery_evidence?` keeps it out of
  `ConceptMastery` and `RungLedger`, while it still counts toward completion
  and workload.

The stamp is named `support_mode`, not `support`, because
`practice_adjustment` already has a `"support"` mode that means something else.
