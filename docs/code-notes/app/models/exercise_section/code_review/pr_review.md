# `ExerciseSection::CodeReview::PrReview`

## The checks and their failure names

`.context_failure` checks the public fields and `.key_failure` the private
key, and each answers nil or one name from `FAILURES`, the first check that
failed, in a fixed order. `.valid_context?` and `.valid_key?` are those same
checks answered as true or false, for grading and the judge, so each rule has
one home. `.evidence_locations` and `.behavior_requirement`, which the judge
reads to compare its blind verdict with the key, wrap the same private checks
and answer nil where the check names a failure. `.assessment_failure` runs
the case, evidence and behavior shape checks on a key or on the judge's reply
and answers the first failure name, and the judge's invalid-assessment
message names it (see "PR Review judge agreement" in
`docs/decisions/system-design-and-debugging.md`). `.key_failure` runs it and
then the case rule, which only the key is held to: an acceptable key names
requirement 1 with identical results, and a flawed key gives two different
results (`behavior_case_mismatch`). A judge's reply is read for its shape
only, since a judge words one result two ways and its acceptable case may
name any requirement ("PR Review judge's own results (2026-12-17)"). The
private helpers each answer either a failure name (a String) or their result
(the evidence locations as an Array, or the behavior's requirement number as
an Integer), and callers tell the two apart by class, so a check and its
result come from one pass.

`CodeReview::Checks` refuses with the name as `failure:`. Before 2026-12-16
the two codes said only that the context or the key was invalid, and E2's
PR Review measurement could not tell which of a dozen checks fired. The
names describe a check, never the requested case: `case_mismatch` and
`behavior_case_mismatch` read the same for either target, so a refusal in
the log says nothing about the case. On a judge reply, `case_mismatch` means
the reply named a case outside `CASES`, since a reply has no requested case
to differ from (`docs/decisions/system-design-and-debugging.md`,
"PR Review limits stated in the prompt (2026-12-16)").

## Limits the prompt states

`REQUIREMENT_COUNT`, `EVIDENCE_COUNT`, the `MAX_*_LENGTH` constants,
`KEY_FIELDS`, `BEHAVIOR_FIELDS` and `EVIDENCE_FIELDS` are read by both the
checks and `PrReview::Generation`, which states each in the prompt. A prose
limit is stated as `.prose_target`, 80% of it, while the check holds the
limit itself; `PrReviewPrompt` states the judge's and the grader's limits
the same way. `PATH_PATTERN` is the one regular expression no prompt can
read, so `PATH_RULE` beside it says the same rule in words, ending in
`PATH_EXAMPLE`; the schema line and the `files_invalid` retry line read
`PATH_RULE`, and a spec holds that the pattern accepts the example and
refuses the shapes the words exclude. Change the two together.

## Evidence quotes ignore spacing

An evidence quote resolves through `KeyQuote.line`, the rule changed-line
quotes use, on `LANGUAGE`. Ingest re-indents the code before the checks run,
so a quote copied from the provider's own spacing must still match the
formatted line. A quote of part of a line, or of a line that appears twice,
still fails.
