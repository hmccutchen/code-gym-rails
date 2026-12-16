# `ExerciseSection::CodeReview::PrReview::Judgment`

## What counts as agreeing with the key

`.matches_key?` decides whether the blind judge's keep, or the keep that
confirms an edit, agrees with the planted key. It agrees when the case
matches, the behavior's requirement number matches, and, for a blocker, at
least one evidence line is shared. An acceptable case's requirement is
always 1, so an acceptable keep agrees on the case alone. The judge's
expected and observed
results are checked for shape and length when the reply is parsed, but are
not compared with the key's. Until 2026-12-16 they had to match character
for character, and a paid rerun lost every Guided section that way: the
judge agreed on the case, the requirement and the evidence and only worded
the results differently (`docs/decisions/system-design-and-debugging.md`,
"PR Review judge agreement").

The requirement number comes from `PrReview.behavior_requirement`, so the
behavior rules stay in `PrReview`.

## Naming the failed check

`.parse` raises "invalid or ungrounded PR Review assessment" with the
`PrReview::FAILURES` name `PrReview.assessment_failure` returns, in
parentheses, as a boundary refusal ends with its failure. The name is the
only variable part, so the `[judge_fallback]` log and the measurement
script carry which check failed and never the key or the reply.
