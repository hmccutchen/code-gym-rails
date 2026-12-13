# app/models/exercise_section/guided_steps/kind.rb

What a kind extends to offer Guided steps. It brings in
`StructuredAnswer::Kind`, so the kind reads `parts:` answers, and asks the
kind for one thing, `.guided_steps`, its `GuidedSteps::Config`.

- **Answers.** `.written_part_limit` is the config's
  `max_written_length`, and `.answer_in_words` gives prompts the steps in
  words, or the stored answer when it does not decode.
- **Boundary.** `.guided_parts_refusal` names the refusal for a Guided
  section without usable steps (`parts_unusable`) or an Independent one
  with steps (`parts_unexpected`), or nil. The kind raises it through its
  own `refuse!` call with its own message, so each code still appears in
  the kind's source, which `refusal_codes_spec` reads, and the kind lists
  both in `.refusal_codes` with a `RetryReasons` line for each. `.arrange_guided_steps!` rolls the options
  and returns the keyed entries for the kind to store under its answer key.
- **Shared prompt text.** `.guided_generation_guidance`,
  `.guided_schema_fields`, `.guided_judge_task`, `.guided_judge_line` and
  `.guided_grading_sentence` are the lines every stepped kind shares,
  filled in from the config. The kind places them in its own guidance,
  schema, judge and grading note, so its text stays on the kind beside
  every other kind's. With `choices` false they leave out every sentence
  about options. The judge never sees a key, so none of these lines asks it
  to check one.
- **Review.** `.guided_answer_lines` is `GuidedSteps.answer_lines` with the
  kind's config. It is not named `answer_lines`, which the base class uses
  for a plain answer and a self-rating.
