# app/prompts/generation_prompt/retry_reasons.rb

## `LINES`

One fixed line per recorded cause of a turned-down section (#610): the four judge principles from `JudgeVerdict::PRINCIPLES`, one `debugging.<defect>` line for each of the Debugging judge's six defects (`ExerciseSection::Debugging::Judgment::DEFECTS`, CG-01.14), and every `<kind>.<check>` code a kind's `.reject_unusable!` refuses with (`ExerciseSection.refusal_codes`), or, for a code that names its failed check, one `<kind>.<check>.<failure>` line per name in the kind's `.refusal_failures`. The owner asked for a fixed line only, so a line never carries the judge's free-text `reason` or `evidence`, or any part of the rejected draft.

The judge lines restate the principle for the writer rather than copying `SectionJudgePrompt`'s definitions, which tell the judge when to reject. The Debugging defect lines do the same for `DebuggingPrompt::DEFECT_GUIDANCE`: they describe, in the past tense, what was wrong with the case the writer is replacing. The cap lines read their numbers from the kind's constant, so a cap change moves the line with it. Each Guided kind's `parts_unusable` line comes from `.guided_parts_unusable`, which reads the kind's `GuidedSteps::Config`: `short_text_length` for the limit (the bound the draft was refused for, never the lower `short_text_target` the generation prompt asks for), `choices` for whether the line names an option or a step that offered options, `key_text_length` for the hidden "why" of a kind with choices (the boundary refuses a "why" past it under the same code), and `step_order`, for a kind with a fixed order, to name which steps must be written and which must offer options. Code Review's line comes from the same builder. System Design's `requirements_unusable`, `constraints_unusable` and `answer_key_incomplete` lines name the boundary's own limits, `MAX_SHORT_TEXT_LENGTH` and `PlantedKey::MAX_LENGTH`, never the lower target its generation prompt asks for.

`PR_REVIEW_FAILURE_LINES` holds a line for each name in `PrReview::FAILURES` in place of the two codes' own lines (2026-12-16), so a retry learns which check refused its draft and the limit that check holds, read from the constant it reads. None of them names a case: the target is already in the retry's own prompt, and a refusal must read the same whichever case was requested, so `behavior_case_mismatch` states both rules.

`generation_prompt_retry_reasons_spec` holds the keys to exactly the principles, the Debugging defects and the refusal codes or their failure names, so a new check or principle without a line fails, and keeps one snapshot per line in `spec/fixtures/retry_reason_snapshots/`.

## `.line`

Returns nil for a cause not in the table, and `GenerationPrompt#fixed_concept_line` then names no reason, so the prompt never claims a cause it doesn't have.
