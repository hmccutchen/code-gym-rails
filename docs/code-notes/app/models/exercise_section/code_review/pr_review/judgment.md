# `ExerciseSection::CodeReview::PrReview::Judgment`

## What counts as agreeing with the key

`.matches_key?` decides whether the blind judge's keep, or the keep that
confirms an edit, agrees with the planted key. An acceptable keep agrees
when the case matches, whatever requirement number its behavior names. A
flawed keep also needs the key's requirement number and at least one shared
evidence line. The judge's expected and observed results are checked for
shape and length when the reply is parsed, and are never compared with the
key's or with each other. Until 2026-12-16 they had to match the key's
character for character, and a paid rerun lost every Guided section that
way (`docs/decisions/system-design-and-debugging.md`, "PR Review judge
agreement"). Until 2026-12-17 the reply also had to meet the key's case
rule, identical results and requirement 1 for an acceptable case, and the
next rerun lost every remaining drop to it ("PR Review judge's own results
(2026-12-17)" in the same doc).

The requirement number comes from `PrReview.behavior_requirement`, so the
behavior rules stay in `PrReview`.

## Naming the failed check

`.parse` raises "invalid or ungrounded PR Review assessment" with the
`PrReview::FAILURES` name `PrReview.assessment_failure` returns, in
parentheses, as a boundary refusal ends with its failure. The name is the
only variable part, so the `[judge_fallback]` log and the measurement
script carry which check failed and never the key or the reply.
