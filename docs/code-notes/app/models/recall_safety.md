# RecallSafety

A section kind opts into recall safety checks explicitly and checks
whether the current section has enough content to inspect. A question's
`safe_contexts` must also authorize the exact kind and concept, and its
conflict metadata must clear every active section. The rule scans the
section's nested text for reviewed overlap terms. Hidden concepts and
answer keys take precedence over any bank entry. Kinds declaring answer-key
fields remain excluded. Actual section keys are also checked against the shared
`ExerciseSection.all_answer_key_fields` registry: an unexpected key blocks
recall even when its value is nil or empty. Architecture, Pattern and Challenge
check their own task shapes. The section's concept must also belong to
its vocabulary in the exercise language. Only pairs explicitly named
by each question are eligible. Each pair and its exclusions require human review.

Run the same check before offering a question and before releasing
feedback. A term list cannot establish semantic independence for future
generated content. See the [daily recall decision](../../../decisions/daily-recall.md).
