# app/models/exercise_section/support_modes.rb

The two support modes from CG-01: Guided (the exercise breaks the task into
parts) and Independent (the learner decides how to approach it).

- **Variant objects.** Each mode is a variant with the same shape as Code
  Review's types: `key`, `eligible_context?`, `plan_fields` and
  `delivered?`. The keys (`system_design_guided` and so on) are unique across
  every kind, and the `exercise_additions_requested_variant` check accepts
  each only with its own kind.
- **A request, not a decision.** `plan_fields` returns
  `requested_support_modes: { kind_key => mode }`, the Add request.
  `DailyPlan::SupportMode` turns the request, the plan's targets, the
  standing choice and `#default_support_mode` (Guided at the rungs in
  `#guided_default_rungs`, until `GUIDED_PASSES_TO_INDEPENDENT` passing Guided
  sections in a row, counted by `GuidedPasses`) into the plan's
  `support_modes`.
- **Which rungs start Guided.** `#guided_default_rungs` returns
  `GUIDED_RUNGS` (junior), so System Design and Debugging behave as before.
  It is a temporary hook for CG-03.3: a kind gaining Guided steps in slice B
  overrides it with an empty list while it is built and measured, and slice
  D, which offers those kinds with Guided at junior as the owner decided,
  removes the hook. See
  [Guided steps for more kinds](../../../../decisions/system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033).
- **The plan names the mode, the section records it.** `ProblemSetIngest` stamps
  `support_mode` on that kind's section and strips any provider copy, since
  it is one of `SERVER_STAMPS`. It refuses a plan that names a mode for a
  kind whose `support_variants` hold no such mode, so a guided stamp only
  ever lands on a kind that offers that mode. `ExerciseSection.mastery_evidence?` keeps any guided section out of mastery. The format label alone proves nothing: the
  stamp is what was delivered.
- **Evidence.** `.guided?` reads the stamp. `SectionDemand` counts a guided
  section as reduced demand, and `ExerciseSection.mastery_evidence?` keeps it out of
  `ConceptMastery` and `RungLedger`, while it still counts toward completion
  and workload.

The stamp is named `support_mode`, not `support`, because
`practice_adjustment` already has a `"support"` mode that means something else.
