# app/models/exercise_section/pattern.rb

## Guided steps (CG-03.3)

Pattern extends `ExerciseSection::SupportModes` and
`ExerciseSection::GuidedSteps::Kind`. Slice B built the Guided mode
without offering it. Since slice D, `.addition_variants` and
`.standing_variants` are its `support_variants` (`pattern_guided`,
`pattern_independent`), so Add and Setup offer both, as they do for System
Design. `DailyPlan::SupportMode` applies the shared rule: Guided at junior
until `GUIDED_PASSES_TO_INDEPENDENT` passing Guided Pattern sections in a
row, Independent at every other rung, and Independent for a section the
plan targets. The reasoning is in
[Guided steps for more kinds](../../../../decisions/system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033).

- **Steps.** `GUIDED_STEPS` asks for 3 or 4 steps, each a choice or a
  short written answer, then a synthesis. A choice step's best option is
  "the sample design's choice": the grading sentence counts a different
  choice as a miss only when it fails a caller, change or case the stated
  problem describes, and `.miss_reason` still forbids "it isn't the named
  pattern".
- **One findable issue.** When the concept calls for one findable issue,
  `GUIDED_STEPS_LINE` forbids a step that names it or points at it. It
  makes no claim that every Pattern section holds one, since a concept
  that only asks for a design plants none.
  The meta-skill rule itself stays in
  `GenerationPrompt::ConceptGuidance#meta_skill_framing_guidance`, stated
  once for every host.
- **No scaffold.** A Guided schema leaves out `answer_scaffold`,
  `GuidedSteps.arrange!` drops one a provider sends anyway, and
  `.scaffold_labels` is empty on a section with steps, so the steps take
  the scaffold's place. The Guided grading note names the steps where the
  Independent one names the scaffold labels.
- **Independent stays as it was.** The guided guidance, schema fields,
  judge task and line, review lines and grading note are added only when
  the mode or the stored section is Guided. A plan with no mode renders
  the same prompt as an Independent one, and an Independent section is
  refused if it holds steps (`parts_unexpected`).
- **Answer key.** `.answer_key_fields` is `answer_key`, which only a Guided
  section has, holding `answer_key.parts`. Pattern builds no key entries of
  its own, so `GuidedSteps.arrange!` drops any `answer_key` the provider
  sends, and an Independent row has none.
