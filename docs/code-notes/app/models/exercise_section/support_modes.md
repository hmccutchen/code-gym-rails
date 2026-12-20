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
  `GUIDED_RUNGS`, until `GUIDED_PASSES_TO_INDEPENDENT` passing Guided
  sections in a row, counted by `GuidedPasses`) into the plan's
  `support_modes`.
- **Which rungs start Guided.** `GUIDED_RUNGS` (junior) holds for every kind
  with support modes: System Design, Debugging, Pattern and Architecture.
  CG-03.3 slice B added a temporary hook, `#guided_default_rungs`, so Pattern
  and Architecture could return an empty list while they were built and
  measured. Slice D offered both with Guided at junior, as the owner
  decided, and removed the hook, so no kind can set its own Guided rungs. See
  [Guided steps for more kinds](../../../../decisions/system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033).
- **Chosen types that can't be guided.** `#guided_format?(plan:)` is true
  for every kind. A kind overrides it when a type the learner chose in Add
  or Setup has no Guided steps; `DailyPlan::SupportMode` then plans that
  section Independent. It runs before the delivery-variant roll, so it
  never sees a rolled format: on an automatic day the mode stands, and a
  kind's roll must land only formats with steps. Code Review overrides it
  for Bug Hunt, which the roll never lands (`code_review/guided.md`,
  CG-03.4 slice B).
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
