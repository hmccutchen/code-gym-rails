# app/models/exercise_section/guided_steps/kind.rb

What a kind extends to offer Guided steps. It brings in
`StructuredAnswer::Kind`, so the kind reads `parts:` answers, and asks the
kind for one thing, `.guided_steps`, its `GuidedSteps::Config`. The kind
must also extend `ExerciseSection::SupportModes`: the refusal reads the
planned mode, and only a kind whose `support_variants` offer Guided gets the
`support_mode` stamp that the judge, grading and mastery read.
`guided_steps_contract_spec` checks every kind that extends this module.

- **Answers.** `.written_part_limit` is the config's
  `max_written_length`, and `.answer_in_words` gives prompts the steps in
  words, or the stored answer when it does not decode.
- **Boundary.** `.guided_parts_refusal` names the refusal for a Guided
  section without usable steps (`parts_unusable`) or an Independent one
  with steps (`parts_unexpected`), or nil. Every stepped kind, System
  Design included, calls the private `.reject_unusable_steps!` from its
  `.reject_unusable!`, which raises it with a message naming the kind and, for `parts_unusable`, `.guided_unusable_reason`. That hook is
  `GuidedSteps.unusable_reason`, which also checks a fixed step order when
  the config declares one (`code_review/guided.md`); `refusal_codes_spec` reads this file as well as
  the kind's own source for a kind that extends it. Each kind lists both
  codes in `.refusal_codes` with a `RetryReasons` line for each. `.arrange_guided_steps!` rolls the options
  and stores the keyed entries under `answer_key.parts`, beside the
  entries the kind built itself and passes as `key:`; anything else under
  `answer_key` is dropped. A kind that plants a key (`.planted_key?`) keeps
  it by default: `key:` defaults to the section's key, read through
  `PlantedKey.read`, when that is a Hash, which ingest has already cleaned (`clean_planted_keys!` runs
  before `arrange_sections!`), so the step keys land beside it. A kind with
  no planted key still defaults to an empty key, so nothing the provider
  sent survives. CG-03.4 slice A added the default for Code Review, whose
  key holds `issue`, `why_it_matters` and `fix`. Such an `answer_key`
  then holds the planted fields plus `parts`, each with one writer, so a
  reader must read the planted fields only, never the hash's size or
  whether `answer_key` is present. Slice B built that reader,
  `PlantedKey.read`, which every reader of a planted key goes through. A written-only kind (`choices` false) passes no
  key and stores no `answer_key`, so it can leave `.answer_key_fields`
  empty and stay a recall context.
- **Defaults a kind gets.** `.judge_task_for` and `.judge_guidance_for`
  answer with the guided task, and `.guided_judge_guidance` (the guided
  line followed by `.guided_edit_line`, composed in that one method, which
  Code Review's own routing calls too), for a section stamped Guided, and with the kind's
  own task and guidance otherwise, so an Independent judge prompt is
  unchanged. `.guided_edit_line` says which prose the judge may reword,
  named from the kind's `.prose_fields`, keeps a rewritten teaching note
  within `ExerciseSection::MAX_TEACHING_NOTE_LENGTH`, and sends an issue
  that lies only in a step or the synthesis to keep or reject. In the
  2026-12-14 re-measure, Guided Architecture had no judge guidance of its
  own, and two judge replies were refused at `JudgeVerdict`'s boundary: an
  edit with empty `fields` for an issue in a step it may not rewrite, and
  an edit whose only rewrite was a teaching note past the limit. `.scaffold_labels` is empty for a section
  that stores steps, so a scaffolded kind's labels never fill or strip a
  stepped answer. `.answer_partial` is `responses/answers/guided_kind`.
  `.samples_shown?(section_data, review)` tells that partial whether a
  reviewed section may show its keyed options and their reasons; it is
  true for every kind unless the kind overrides it, as Code Review does
  for a Guided PR Review.
  System Design keeps the shared `.judge_task_for` and overrides
  `.judge_guidance_for` and the partial with its own, since its guidance
  wraps the mode line in its solve-first paragraph. Its override ends with
  its own edit sentence and does not use `.guided_edit_line`, so its live
  judge text stays word for word; `guided_steps_spec` pins it.
- **Shared prompt text.** `.guided_generation_guidance`,
  `.guided_schema_fields`, `.guided_judge_task`, `.guided_judge_line` and
  `.guided_grading_sentence` are the lines every stepped kind shares,
  filled in from the config. The generation guidance, judge line, judge
  guidance and grading sentence take a config as an optional argument,
  defaulting to `.guided_steps`, so a kind whose formats word their steps
  differently (Code Review's multi-file steps, `code_review/guided.md`)
  passes the one for the section. The kind places them in its own guidance,
  schema, judge and grading note, so its text stays on the kind beside
  every other kind's. With `choices` false they leave out every sentence
  about options. With a `step_order`, `.guided_judge_line` drops the
  rejection for steps that add up to the whole task, since fixed roles
  cover it by design; a kind adds what its order means for the judge by
  overriding the line and calling `super`. The judge never sees a key, so none of these lines asks it
  to check one.
- **Review.** `.review_answer_lines` gives a Guided section its steps and
  the self-rating, and any other section the base class's `answer_lines`,
  so an Independent review context is unchanged. `.guided_answer_lines` is `GuidedSteps.answer_lines` with the
  kind's config. It is private, since it prints answer-key text and only
  the kind's own review context calls it. It is not named `answer_lines`, which the base class uses
  for a plain answer and a self-rating.
