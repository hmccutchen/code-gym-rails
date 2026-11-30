# RecallSafety

A section kind opts into recall safety checks explicitly and checks
whether the current section has enough content to inspect. A question's
`safe_contexts` must also authorize the exact kind and concept, and its
conflict metadata must clear every active section. The rule scans the
section's nested text for reviewed overlap terms. Hidden concepts and
answer keys take precedence over any bank entry. The initial bank uses
the build-versus-buy architecture context, with review of that context
and each item's exclusions required before launch.

Run the same check before offering a question and before releasing
feedback. A term list cannot establish semantic independence for future
generated content. See the [daily recall decision](../../../decisions/daily-recall.md).
