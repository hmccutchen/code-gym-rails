# Architecture recall context

Architecture opts into recall when a section has a usable question,
scenario and two or three usable options. The per-item allowlist
supplies the eligible architecture concept. Every active section must
also clear the separate overlap checks in `RecallSafety`.

A human technical reviewer must approve any new positive context and
its exclusions before launch. See the [daily recall decision](../../../../decisions/daily-recall.md).

## Guided steps (CG-03.3)

Architecture extends `ExerciseSection::SupportModes` and
`ExerciseSection::GuidedSteps::Kind` with written steps only
(`GUIDED_STEPS`, `choices: false`): one step for each constraint the
scenario states, 2 or 3 of them, asking what that constraint requires or
rules out without walking through the options, then a synthesis where the
learner weighs the options against all the constraints and states the
decision. `CONSTRAINT_COUNT` is that range:
the config's `part_count` and the "2-3 concrete constraints" in the
generation guidance and schema all read it, so the step count and the
scenario's constraint count cannot drift apart. An architecture question rarely
has one best option, so no step is a keyed choice. Since slice D, Add and
Setup offer `architecture_guided` and `architecture_independent`
(`.addition_variants` and `.standing_variants` are its `support_variants`),
and `DailyPlan::SupportMode` plans Guided at junior by the shared rule. See
[Guided steps for more kinds](../../../../decisions/system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033).

- **Options stay.** A Guided section keeps its `options`, so the
  synthesis has something to weigh and `.recall_context?` still holds.
- **Steps stop short of the decision.** Slice B's steps asked how the
  options fared against each constraint, which filled in the whole
  options-against-constraints table: the steps then added up to the
  decision, against the shared guidance and the Guided judge line, and the
  judge rejected 6 of 12 sections as `reasoning_failure` in the re-measure.
  The owner chose on 2026-12-14 that each step asks only what one
  constraint requires or rules out (`GUIDED_STEPS_LINE`, `step_examples`),
  and the weighing happens in the synthesis.
- **No answer key.** Written steps key nothing, so `GuidedSteps.arrange!`
  stores no `answer_key` for a kind whose config has `choices` false,
  drops one the provider sends in either mode, and
  `.answer_key_fields` stays empty. This matters for recall:
  `RecallSafety` refuses any kind that declares an answer-key field or any
  section that holds one, and Architecture is the only recall context, so
  declaring `answer_key` here would end daily recall for every day.
  Recall stays safe beside an Independent or a Guided section. The
  `reference` block is not an answer key, so it stays where it is stored.
- **A Guided section's reference waits for submission.** The reference's
  explanation, per-option tradeoffs and senior lens answer the steps, so
  for a Guided section (`.reference_held_until_submitted?`) the owner chose
  on 2026-12-14 to hold it back until the learner submits. One rule,
  `.without_held_reference`, drops `REFERENCE_FIELD` from both views of an
  unsubmitted section: `.visible`, what the learner may see, and
  `.judge_visible`, what the section judge sees. Slice D moved the rule
  into `.visible` (owner, 2026-12-14). Before that only the body partial
  and `.judge_visible` checked it, so `DailyExercise#visible_section`, which
  the duck reads, still returned the reference; `SectionContext` never
  renders it, so nothing leaked, but the rule lived in two places that
  could disagree. The body partial now renders
  `submitted ? data : kind.visible(data)`, as the Debugging answer partial
  does, and shows the reference on the submitted dashboard and in History.
  `.reference_opens_before_answer?(section)` starts the concept reference
  closed, as System Design's does; slice D made the section a required
  argument for every kind, so no caller can ask without one and get the
  Independent answer by default. `.visible` covers the page, the duck and
  the judge. The explanation, learner item extraction and the recall
  question read the section through `SectionContext`, which never renders
  `reference`. Recall is the recorded exception to `.visible` (owner,
  2026-12-14): `DailyRecallPreparation#public_sections` captures sections
  through `ExerciseSection.section_without_answer_keys`, so a Guided
  reference is in them, and only `SectionContext` keeps it out of the
  recall prompts. Moving recall onto `DailyExercise#visible_section` would
  also change Debugging's recall input. `recall_question_prompt_spec` and
  `recall_judge_prompt_spec` pin both prompts.
  Moving it under `answer_key` would have stopped daily recall (see No
  answer key above), and it needed no change to stored data. An
  Independent section shows and judges its reference as before. The
  generation-time `[difficulty_diagnostics]` log still carries it, as it
  carries every delivered section.
- **Independent stays as it was.** The guided guidance, schema fields,
  judge task and line, review lines and grading sentence are added only
  when the mode or the stored section is Guided; a Guided schema leaves
  out `answer_scaffold`, and `GuidedSteps.arrange!` drops one a provider
  sends anyway.

## No option breaks a must-hold limit (CG-07.5)

`generation_guidance` asks, right after the options line and in both modes,
that no option break a limit or guarantee the scenario says must hold, and
that the options differ in how well each does against the stated
constraints and in their consequences. `OPTIONS_JUDGE_LINE` is the same
rule for the section judge, plus a guard against over-rejecting: an option
that meets a limit at a cost, or does badly against a stated fact that sets
no limit, is the intended tradeoff. `.judge_guidance` returns the line for
an Independent section, and `.guided_judge_guidance` puts it in front of
the shared Guided line. Both read `MUST_HOLD`, so they name the same gate.
A breach is a reject as `reasoning_failure`, never an edit, since options
are not prose fields. The generation line avoids "fare against", which a
spec keeps out of the Guided guidance, since steps that asked how each
option fared against one constraint added up to the decision. See
[Architecture decision quality](../../../../decisions/architecture-decision-quality.md).
