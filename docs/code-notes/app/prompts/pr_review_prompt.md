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

## The reply limits each prompt states

`PrReview::Judgment.parse` and `PrReview::Grading.parse` hold the judge's
and the grader's replies to `PrReview.short_line?` and the `MAX_*_LENGTH`
constants, and a judge reply that fails drops the section with no retry.
So `.judge_system` and `.grading` state those limits, read from the same
constants, at `PrReview.prose_target` (80%) for prose and at the real
limit for a quoted code line, plus the one-line rule (2026-12-16). The
edited fields' limits come from `Judgment::EDIT_LIMITS`, the map the edit
check reads. Both prompt families' snapshots were re-recorded for this.

## The private cross-check

`.grading` reads the section's key through `PlantedKey.read!`, which raises
`KeyError` when it is missing, as the `fetch` it replaced did. A Guided
PR Review's key also holds the step keys under `parts`; `PlantedKey.read!`
leaves them out and `.grading` slices `case` and `evidence`, so the
cross-check prints the same text for a Guided and an Independent section.
Routing it through the one reader keeps `planted_key_readers_spec` true for
every reader.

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

## A Guided PR Review (CG-03.4 slice E, offered since E3)

A Guided section adds to both requests; an Independent section's text is
byte for byte.

- **The judge.** The judge solves the artifact blind and its verdict is
  compared with the key, so it must not see the choice steps: their options
  include the fixed "nothing blocks merging" phrases and the blocker's
  consequence and fix. `.guided_judge_block` adds, after the artifact and
  the files, step 1's prompt and the synthesis prompt only, and asks the
  judge to reject as `reasoning_failure` a prompt that hints whether the
  change is acceptable or flawed or points at where (owner, 2026-12-16).
  The judge can edit only the scenario and question, so a problem in a
  prompt means a rejection. `.written_prompt_lines` picks the written steps
  by role from `PrReview::Guided::STEP_ORDER` and numbers each with
  `Guided.step_number`, then adds the synthesis by its id. The block's
  wording says "two written prompts" and "first a written step, then
  choices"; the Guided spec asserts both against `STEP_ORDER`, so a new
  role there fails it before the wording goes false.
- **The grader.** `GUIDED_GRADING_LINE` says that choosing step 3's
  approve phrase is an approval and choosing a step 3 option that names a
  blocker is a request for changes, so the grader reads the learner's
  choices as a disposition. The phrase and step number come from
  `PrReview::Guided`.

