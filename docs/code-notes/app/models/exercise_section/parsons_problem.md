# app/models/exercise_section/parsons_problem.rb

## `ExerciseSection::ParsonsProblem`

Blocks are stored in their correct order, so a correct answer is the identity permutation and grading never has to ask the AI whether an order is right.

## `TOKEN_LENGTH`

Sixteen characters is long enough that guessing a token isn't worth trying, and short enough to read in a DOM inspector.

## `BLOCK_COUNT` and `.reject_unusable!`

`BLOCK_COUNT` is the one statement of the five-to-eight-block contract. The generation guidance and the schema read it for their wording, and `.reject_unusable!` refuses a new draft outside it, so the prompt and the check cannot disagree. Fewer than five blocks leaves little to order, and more than eight turns the task into busywork on a phone. A draft with no list, an empty list or a blank or non-text block is refused as `blocks_missing`; a usable list of the wrong size as `blocks_count`. When Parsons is the draft's only section, as on a normal one-exercise day, the refusal leaves nothing usable: ingest raises `UnusableSectionError` and the generation fails as `invalid_response`, the same path every refusing kind takes. The section retry, whose line lives in `GenerationPrompt::RetryReasons`, is reached only when another section survives the draft or a judge retry comes back malformed.

The check runs only at ingest. A stored set from before it, which may hold fewer blocks, still renders, saves, submits and grades, because no reader calls `.reject_unusable!`.

## `.arrange!`

The scramble is rolled once at ingest and persisted as `display_order`, so every view shows the same scramble. It is never the identity order, which would be pre-solved.

## `.fixed_rating`

The computed rating replaces whatever the grader returned. It is only reached for an answered section, and `.answered?` needs at least one block, so an empty block list never reaches it.

## `.block_token`

Tokens are opaque so that sorting the blocks by token cannot solve the puzzle. The HMAC also signs a digest of the problem, because regeneration reuses the exercise row and a token must not carry over to a different puzzle.

## `.token_answer`

The page renders the answer as tokens. Rendering the stored positional order beside the tokens would reveal which token maps to which block id.

## `.excluded_vocabulary_keys`

A positional diff cannot grade concepts that have no right or wrong order, so those groups are excluded here. They have other hosts (see `annotate_retention_concept`).

## `.parse_order`

Returns `[]` for a malformed answer, so grading reads it as every block misplaced instead of raising.

## `.normalize_order`

Saved orders arrive as free-form params. A partial order would drop blocks, and the next autosave would persist that loss, so anything that is not a full permutation normalizes to `[]`.

## `.review_context`

The review context has no answer line: Ruby has already graded the order, and a value like `order:2,1` means nothing to the reviewer as prose.

## `.grading_note`

Only an answered section is graded, and a section with no blocks can never be answered, so the note assumes blocks exist.

## `.walkthrough_note`

The walkthrough has no answer to score, so the grader is given only the correct block order (shared with `.grading_note` through `.correct_block_order`) and asked to explain why each block belongs where it does. With no stored blocks it says the exercise data is unavailable.

## `.describe_mismatches`

Normalizes and pads the submitted order the same way `.grade` does, so the description the reviewer gets cannot contradict the score.
