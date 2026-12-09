# Objections to a missed point in a review

The CG-02 roadmap lets a learner contest a specific claim while preserving
the original assessment. A learner can disagree with a missed point even
when the overall grade was favorable or the review never qualified for
finding-specific practice.

## What the objection identifies

A row in `review_objections` belongs to the daily response. It identifies
the section and the zero-based position in the grader's original `missed`
list. It stores the claim text, the section's AI grade, the learner's
explanation and the time of the objection. The response already retains
the submitted answer and the link to the exercise. A single response
foreign key supplies ownership and cascades deletion.

The position is in the as-graded list before removing blanks. Repeated
wording in two positions identifies two distinct claims. A historical
string-valued miss occupies position zero. The position in the displayed
list can differ because the prose judge can merge points and does not
persist a mapping for the rewrite. A future form must show the original
claim the learner is contesting. Its writer must verify that claim and grade
against the owned, submitted, answered and graded section before saving.
See [Review prose judge](review-prose-judge.md).

The learner's explanation is limited to 1,000 characters, the existing
limit for a review follow-up question. The original claim is retained in
full. Both texts are private and filtered from Rails parameter logging.
An ordinary follow-up question or a correction to the learner's own
difficulty rating remains a separate action.

## Delivery and evidence

This release adds empty storage. Existing reviews are not backfilled.
It introduces no write endpoint or change to review and planning behavior.
Apply the migration before deploying a future writer. Once there are
objections, keep the table on application rollback. The down migration
refuses to drop a populated table.

A later PR must define how the learner submits an objection and what
independent evidence can corroborate the disputed claim before it affects
subsequent training. Recording a disagreement alone supplies neither a
replacement grade nor mastery credit. The original grade and past mastery
receipts stay available.
