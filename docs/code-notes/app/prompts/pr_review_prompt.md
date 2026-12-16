# `PrReviewPrompt`

Authentic PR Review's judge and grading text moved here from
`PrReview::Judgment` and `PrReview::Grading` under `app/models` (#955), as
the "One class per prompt family" pattern asks. The rendered text did not
change: the `judge__code_review_pr_review_*` and
`review__code_review_pr_review_*` snapshots, recorded before the move, still
pass without being re-recorded.

## What stayed in the models

- `PrReview::Judgment` keeps the reply's schema (`.schema`), its parse and
  the key match. `.judge` reads the schema from there, so the request and
  the parse share one definition.
- `PrReview::Grading` keeps `.public_context`, the section's lines in the
  day-level context, beside every other kind's `.review_context`, and the
  fixed feedback for an unavailable or skipped grade.
- `PrReview::Generation` keeps the generation guidance and schema fragment,
  beside every other kind's `.generation_guidance` and `.schema_fragment`,
  which the section-kind registry owns.
- `PrReview::BEHAVIOR_GUIDANCE` stays on `PrReview`, since both the
  generation guidance and the judge read it.

## The private cross-check

`.grading` reads the section's key through `PlantedKey.read!`, which raises
`KeyError` when it is missing, as the `fetch` it replaced did. A PR Review
key never holds Guided `parts`, so the text is unchanged; routing it through
the one reader keeps `planted_key_readers_spec` true for every reader.

## How shared code reaches it

A model may not name a prompt class: prompts read models, so the reverse
would be a loop `Archspec.rb` refuses. `SectionJudgePrompt` and
`ReviewPrompt` already receive the variant module from the kind
(`kind.judge_variant`, `kind.grading_variant`) and hand it to
`VariantPrompts.for`, a closed map from each variant module to its prompt
class. Neither names PR Review, and a new variant adds a map entry and a
prompt class.

Both methods read `PromptStandards::PLAIN_LANGUAGE_STANDARD` themselves
rather than taking it as an argument; the callers always passed exactly
that text.

The prompts say "two files" and "both files" outright.
`pr_review_foundation_spec` fails if `PrReview::FILE_RANGE` stops being
exactly `2..2`, so widening the range means rewording them (#954).
