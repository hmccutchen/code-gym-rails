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
persist a mapping for the rewrite. Today and History offer the original
wording and numbered position for each missed point in a submitted,
answered and graded section. The writer verifies the selected claim and
grade against the learner's response. If the assessment changed while
the form was open, the learner can reread the choices before submitting.
See [Review prose judge](review-prose-judge.md).

The learner's explanation is limited to 1,000 characters, the existing
limit for a review follow-up question. The original claim is retained in
full. Both texts are private and filtered from Rails parameter logging.
Learners can read their saved explanation alongside the claim when they
revisit the review. Repeating the same explanation for the same claim
adds no row. A different explanation adds to the history.

## How later practice uses the evidence

An objection records disagreement. It leaves the submitted answer,
original grade, assessment and mastery receipts intact. The learner's
explanation goes to storage and the learner's review only. There is no
provider adjudication step.

New finding offers, immediate and scheduled generation, and reinforcement
objectives for Recall exclude a finding tied to that disputed claim.
The saved choice stays on record. Generation rechecks the claim before
delivering a new targeted exercise. An exercise already delivered can
still be answered and assessed against its frozen criterion, and previously
recorded results remain available.

Conventional protected practice can still respond to the section's grade.
When it captures optional guidance from that section, it skips the
disputed wording and uses another missed point if one is available.
Work already captured with conventional guidance can finish.

Further engineering work can supply independent evidence for the same
reasoning. A new source must meet the ordinary finding evidence checks.
A later grade, a Recall answer or a separate qualifying source does not
settle the learner's objection to the earlier claim. See
[Finding-specific practice](finding-specific-practice.md).

## Rollout

Railway normally starts web and worker deployments concurrently. Both
Puma requests and background jobs can deliver exercises. The #933 migration
created storage only. For this release the owner uses the following order.

1. Before merging the writer, hold automatic production deployments for
   both services. Confirm the #933 migration has completed and the
   `review_objections` table exists in the target database.
2. Temporarily close web admission. Stop old workers from taking more jobs.
   Drain or stop in-flight web requests, jobs and generation one-offs.
   Retire every old web and worker replica and verify that no old process
   can still deliver an exercise.
3. Start the worker at the reviewed commit, then start web at the same
   commit with admission still closed. Verify both services are healthy
   and every running replica uses that SHA before reopening web admission
   and restoring automatic deployments.

If the owner cannot enforce that order, keep the writer unexposed. Deploy
the objection-aware readers in a separate release, verify every older
process has retired, then release the writer separately. Neither route
requires a backfill.

After the first objection, keep the table on rollback. Use an
objection-aware version for both services. If one is unavailable, keep
web admission and generation paused until compatible readers are restored
and verified. The down migration refuses to drop a populated table.

## Historical Progress qualification

Progress uses the existing exact original-claim matcher for the actual sources
selected by `RungLedger`. Its contextual reader loads the selected original
reviews, including `graded_prose`, because the ledger's ratings-only projection
cannot match original missed claims. A contested source remains recorded and
its standing stays unchanged. Later deciding work can change the current source
qualification without deleting or adjudicating the older objection.

See [Progress standings](the-progress-page-shows-the-rung-each-concept-is-held-at.md)
for presentation and the [final advancement policy](advancement-evidence-standards.md)
for preserved historical effects. No new dispute-adjudication workflow is added.
