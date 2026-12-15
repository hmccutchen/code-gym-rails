# `ReviewPrompt`

The two-stage review's text, moved out of `AiService` (#431). `AiService#build_review_day_context` and `#build_review_section_prompt` still gather each section's values from the exercise and the response. `ReviewGrading` takes the day context as a callable, and `#grade_review` makes each call and stamps `ReviewedSectionResults::RUBRIC_VERSION`. The stamp lives with the evidence rules rather than here, since the competency gate and level suggestions read it through `ReviewedSectionResults` and raising it is a decision about evidence, not about wording.

## `.for_section`

The one place that chooses a section's review prompt: the graded prompt for an answered section, the walkthrough for an unanswered one. It takes `answered:` as a value rather than deciding from the answer text, since `DailyResponse#answered?` is the one authority on that and a prompt class reads no response (#583). An unanswered section's answer text is ignored.

## `.section_prompt`

It takes the rung as a value. `AiService#review_rung` chooses it: the section's stamped `pitched_at`, or else the user's current rung, which reads `KindDifficulty` for the user and so cannot happen in a prompt class.

## `RATING_RUBRIC`

Stated once, in the day-level system prompt, so the section prompts never repeat it and the grader reads one definition of the four ratings.

## `.walkthrough_prompt`

It shares the entry rules and the JSON header with `.section_prompt` but leaves out the per-kind grading note on purpose: a grading note brings grading instructions into a prompt that must request no grade. In its place it reads the kind's `walkthrough_note`, empty except for Parsons, which supplies the correct block order. It never asks for "rating" or "essential_gaps".

Both prompts end with the same fields, and the `improved_code` field line reads the kind's `.improved_code_instruction(section:, answered:)`. That hook is the one place a kind says what its improved code should hold, so the walkthrough gets it too. Before #642 pattern, plan review and pseudocode to code said it in their grading notes, which the walkthrough leaves out, so an unanswered section's improved code came with no instruction.

## Approach and next step

`.shared_review_fields` states the `next_step` field for graded sections and
walkthroughs. A graded section asks how an experienced engineer would
start, compares the answer with that approach and names one thing to
study. A walkthrough asks for the approach and study step. The paragraph
uses the existing `next_step` field and the same context the prompt already
receives. See [The approach paragraph](../../../decisions/the-approach-paragraph.md).

## `why:`

The graded prompt and `.for_section` take `why:`, false by default; the walkthrough doesn't take it, because a walkthrough's "missed" list is already "what a good answer covers" and has no gap to explain. When `why:` is true and the kind's `.miss_reason` is present, `.miss_reason_line` adds `MISS_REASON` with the kind's reason filled in at `%{reason}`, on the line right after the grading note. The shared line is the one statement of the rule, and each kind's hook says only what its reason is about, so adding a kind is adding a `.miss_reason`, the same way `.improved_code_instruction` works. No grading note's text changes.

The line asks for the reason inside the entry it explains. A reason written as its own entry would shift the positions `essential_gaps` points at, which `RubricCheck` and the short version's pitfalls read. It asks for an explanation, not a different rating, so `RUBRIC_VERSION` stays where it is, and the prose judge's prompt and route are untouched. The reason is the grader's own reasoning: the line asks it to hedge with "likely" or "could" and never to claim the code ran.

A kind opts in only when its grader can find the reason without a key it isn't shown. `challenge`, `architecture` and `pattern` have no key at all. `architecture` has no single correct option, so its reason forbids "it didn't pick option X", which would invent one. `pattern`'s forbids "it isn't the named pattern", which would assume a model answer. `ambiguity_hunt`'s grader holds the planted list, which has no reasons, so every reason is its own; the reason is given only for a planted ambiguity they missed, so it can't add an unplanted one to "missed". `pseudocode_to_code` has a hidden key, `answer_key.missable_requirements`, that holds exactly this reason, and no grader reads it. Its reason points at the problem statement and the plan only, and ties the reason to the plan, so the grading note's rule that the translated code's syntax is never a fault still holds. A spec plants marker text in each opted-in kind's own key fields and checks it appears exactly as often with the switch on as off. It appears nowhere for the four kinds whose grader sees no key, and only in `ambiguity_hunt`'s planted list, which its grader is shown by design. A second spec fails if the shared line or any kind's reason names a key field or says "planted", except `ambiguity_hunt`'s one phrase "planted ambiguity they missed".

The default `review__*` snapshots pin the prompts with the reason line
absent. The `review__<kind>__miss_reason__prompt` snapshots pin the enabled
form. Both forms include the approach paragraph.
`AiService#build_review_section_prompt` reads `ReviewMissReason.enabled?`
and supplies `why:`.
