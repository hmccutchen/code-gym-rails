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
  with steps (`parts_unexpected`), or nil. The kind raises it through its
  own `refuse!` call with its own message, so each code still appears in
  the kind's source, which `refusal_codes_spec` reads, and the kind lists
  both in `.refusal_codes` with a `RetryReasons` line for each. `.arrange_guided_steps!` rolls the options
  and stores the keyed entries under `answer_key.parts`, beside the kind's
  own key fields, so a kind calls it after it has built its own key.
- **Shared prompt text.** `.guided_generation_guidance`,
  `.guided_schema_fields`, `.guided_judge_task`, `.guided_judge_line` and
  `.guided_grading_sentence` are the lines every stepped kind shares,
  filled in from the config. The kind places them in its own guidance,
  schema, judge and grading note, so its text stays on the kind beside
  every other kind's. With `choices` false they leave out every sentence
  about options. The judge never sees a key, so none of these lines asks it
  to check one.
- **Review.** `.guided_answer_lines` is `GuidedSteps.answer_lines` with the
  kind's config. It is private, since it prints answer-key text and only
  the kind's own review context calls it. It is not named `answer_lines`, which the base class uses
  for a plain answer and a self-rating.
