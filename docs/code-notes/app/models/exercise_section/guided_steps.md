# app/models/exercise_section/guided_steps.rb

The Guided "steps" format, taken out of System Design in CG-03.3.1 so
another kind can offer it by adding settings to its own class. A Guided
section breaks the task into a few steps and ends with a synthesis the
learner writes in their own words. System Design is the only kind using it
so far, and its prompts, pages and stored sections are unchanged by the
move. The plan behind the move, and the owner's answers that shaped it,
are in
[Guided steps for more kinds](../../../../decisions/system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033).

- **Settings per kind.** `Config` holds what differs between kinds: the
  word for the whole task (`noun`, "design"), how many steps
  (`part_count`), how many weaker options a choice step has
  (`other_option_count`), the bounds for prompts and options
  (`short_text_length`) and for `why` (`key_text_length`), whether a step
  may be a choice at all (`choices`), and the phrases the shared prompt
  lines fill in (`step_examples`, `fit_basis`, `miss_basis`). A kind whose
  steps have fixed roles also sets `step_order`, a list of `Role` values
  (a role's name, whether it is a choice, what it asks and an optional
  rule); every other kind leaves it nil. Code Review is the one kind with
  an order (`code_review/guided.md`). The generation lines, the schema
  example, the order check, the judge line and the `parts_unusable` retry
  line all read the order from there, so it is stated once.
  `#option_ids` and `#max_written_length` derive from the counts, so they
  cannot drift from them. `#short_text_target` is `short_text_length`
  less `SHORT_TEXT_HEADROOM` (40 characters): the length the prompt asks
  for, kept below the bound the boundary holds, since a provider asked for
  "240 characters or fewer" sometimes writes 255. One constant serves every
  kind, so a kind sets only its limit and the target follows it. A kind returns its `Config` from `.guided_steps`
  (`GuidedSteps::Kind`).
- **From the provider.** A choice step has `prompt`, `best_option`,
  `other_options` and `why`; a written step has `prompt` alone.
  `synthesis` is a field of its own. `.unusable_reason` is the boundary
  check and `.usable?` is true when it names nothing. With `choices` false,
  any choice step makes the section unusable. With a `step_order`, a step
  whose kind (written or choice) differs from its role's is refused last,
  naming the first step out of place, such as `step 1 offers options, and
  it must be a written answer`.
- **The refusal names the check.** `.unusable_reason` returns the first
  failed check with its measured size against the limit, such as
  `has 5 steps, needs 3-4` or `synthesis runs 386 characters, past 240`,
  and never any draft text. `GuidedSteps::Kind` adds it to the
  `parts_unusable` message, so the `[unusable_section]` log line and a
  measurement can tell a count mismatch from a length. Each text is
  measured after `PlantedKey.text` strips it and checked with
  `PlantedKey.text_within?`, the text bound System Design's lists and
  Debugging's case use too. The retry line stays the same for every
  reason. `.text_reason`, `.counted` and `.range` are public because System
  Design's list and key refusals word their causes the same way.
- **One answer-key field.** `ANSWER_KEY_FIELD` is `PlantedKey::FIELD`, so
  the step keys and a planted key always share one `answer_key`.
- **Arranged once.** `.arrange!` rolls each choice step's option order
  through the `shuffle:` it is handed (a spec passes a fixed one), names the
  options `a`, `b`, `c` by position, and moves the best option's id and
  `why` into `answer_key.parts` under the step's id (`part_1`, `part_2`,
  ...). It stores those entries itself, because `.read` looks for them
  there; a kind that wrote them elsewhere would grade every step as
  "(no key)". The synthesis becomes the last step, id `synthesis`. The page
  and the judge then see only the steps and options, never which is best.
- **A saved section matches its mode.** `.arrange!` turns the provider's
  raw steps into the stored shape, and the stored `answer_key` holds only
  what the server built: the kind's own entries, handed in as `key:`
  (System Design's `reference_design` and `key_decisions`), plus
  `answer_key.parts` for a Guided section of a kind with `choices`. A key
  the provider sent is never kept. With nothing built, the section stores
  no `answer_key` at all: an Independent Pattern, and Architecture in
  either mode. A kind with choices stores `answer_key.parts` even when
  every step it got was written. A Guided section also drops any
  `answer_scaffold` the provider sent, since its steps take the scaffold's
  place; an Independent section keeps its scaffold. The contract spec
  ingests each kind's fixture in each mode with a stray scaffold and a
  stray key and checks the stored shape.
- **Stored steps.** `StructuredAnswer.steps` and `.options` are the shape
  checks; `.read` and `StructuredAnswer`'s answer check both use them, so
  the two never disagree about which stored list is valid.
- **Written length.** `Config#max_written_length` is
  `StructuredAnswer.written_share` for the most steps a section can have
  (`part_count.max` plus the synthesis), so a full Guided answer always
  fits `UserText::MAX_ANSWER_LENGTH`.
- **One reader.** `.read(section, answer)` returns a `Step` per stored
  step: its number, prompt and options, what the learner gave, and its key
  entry. The page, `.answer_lines` (grading) and `.context` read through
  it. `Step#sample_text` is nil when the keyed id names no option.
- **In words.** `.in_words` turns a Guided answer into "Step N: prompt"
  and the chosen option's text or the written text, with no key. It
  returns nil for an answer that does not decode.
- **Before review.** `.context` gives `SectionContext` the steps and
  options for the duck and the other pre-submission contexts, never a
  step's key. It reads only the `parts` list, so `SectionContext` calls it
  once for any section rather than through each kind.
- **Reveal after step 1.** A kind whose later steps would hint at the
  first step's answer sets `Config#reveal_after_first`; only Code Review
  does (CG-03.4 slice D, the owner's answer of 2026-12-16), since its
  consequence and fix options point at where the issue is.
  `.reveal` is the one place that states the rule. It reads the steps,
  the config and the saved answer once and returns a `Reveal`: the lead
  step's id, the ids that can be held (every step after the first but the
  synthesis), the ids held now (all of those while the first step has no
  non-blank answer) and `held?`. A kind that holds nothing gets no lead
  id. `.visible` drops the held steps, so `GuidedSteps::Kind#visible`, and
  through it `DailyExercise#visible_section`, never hands their options to
  the duck. The page partial reads the same `Reveal` and derives nothing
  itself; it renders the held steps `hidden`, and the steps controller
  shows them as soon as step 1 has text. Only pre-submission readers go
  through `.visible`; the submitted page and grading read every step.
- **Grading.** `.answer_lines` is the review context's support line and
  the learner's steps, with each choice step's keyed option labelled as the
  sample's choice. An Independent section gets one line saying no
  breakdown was given.
