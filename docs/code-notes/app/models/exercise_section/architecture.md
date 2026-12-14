# Architecture recall context

Architecture opts into recall when a section has a usable question,
scenario and two or three usable options. The per-item allowlist
supplies the eligible architecture concept. Every active section must
also clear the separate overlap checks in `RecallSafety`.

A human technical reviewer must approve any new positive context and
its exclusions before launch. See the [daily recall decision](../../../../decisions/daily-recall.md).

## Guided steps (CG-03.3 slice B, dormant)

Architecture extends `ExerciseSection::SupportModes` and
`ExerciseSection::GuidedSteps::Kind` with written steps only
(`GUIDED_STEPS`, `choices: false`): one step for each constraint the
scenario states, 2 or 3 of them, asking how the options fare against it,
then a synthesis that states the decision. `CONSTRAINT_COUNT` is that range:
the config's `part_count` and the "2-3 concrete constraints" in the
generation guidance and schema all read it, so the step count and the
scenario's constraint count cannot drift apart. An architecture question rarely
has one best option, so no step is a keyed choice. Nobody can get a
Guided Architecture yet: Add and Setup offer no variant and
`.guided_default_rungs` is empty, so every new section is stamped
Independent. See
[Guided steps for more kinds](../../../../decisions/system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033).

- **Options stay.** A Guided section keeps its `options`, so the steps
  have something to weigh and `.recall_context?` still holds.
- **No answer key.** Written steps key nothing, so `GuidedSteps.arrange!`
  stores no `answer_key` for a kind whose config has `choices` false,
  drops one the provider sends in either mode, and
  `.answer_key_fields` stays empty. This matters for recall:
  `RecallSafety` refuses any kind that declares an answer-key field or any
  section that holds one, and Architecture is the only recall context, so
  declaring `answer_key` here would end daily recall for every day.
  Recall stays safe beside an Independent or a Guided section. The
  `reference` block is not an answer key and is shown as it always was.
- **Independent stays as it was.** The guided guidance, schema fields,
  judge task and line, review lines and grading sentence are added only
  when the mode or the stored section is Guided; a Guided schema leaves
  out `answer_scaffold`, and `GuidedSteps.arrange!` drops one a provider
  sends anyway.
