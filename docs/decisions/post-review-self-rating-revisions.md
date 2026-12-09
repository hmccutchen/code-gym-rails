# Revising a learner's difficulty rating after review

A learner can reconsider how hard a section felt after seeing feedback.
The CG-02 roadmap calls for preserving both the submitted rating and the
correction. The submitted value in `DailyResponse.section_ratings` records
what the learner reported when answering. The AI grade and the AI's
[assessment of the problem's difficulty](post-hoc-difficulty-rating.md)
have separate meanings.

## Storage and compatibility

`section_rating_revisions` stores a correction against its response and
section key. Each row records one of the three learner rating values and
the time of the correction. Within a section, order revisions by
`created_at`, then `id` to break ties. An empty history means the response
has no recorded correction. Older responses keep their submitted values,
including missing ratings. The response's foreign key ownership chain
also removes its revisions during account deletion.

The storage shipped first in [#931](https://github.com/hmccutchen/code-gym-rails/pull/931).
Apply that migration before deploying the web and worker code that reads
corrections. Older application versions continue using the submitted rating.
Keep the table and its contents when rolling back the application.

## Learner choice

Today and History offer a correction on a submitted section with an
answered exercise, a valid original learner rating and a usable grade.
A learner can change the rating again or return to their original choice.
Keep the original value visible whenever a revision is shown.

Each form identifies the revision the learner saw. The writer reads the
owned response under the user and response locks. An unchanged choice
adds no history. A conflicting edit requires the learner to look at the
current rating before deciding again.

## Reconciliation boundary

A grade retry and a mastery replay must be able to recover the inputs used
when the learner submitted. In particular, a completed review may already
have compacted its mastery operations. Appending a correction as another
review would count the same work twice. See
[Daily mastery reconciliation](daily-mastery-reconciliation.md).

A newly planned exercise can use the latest correction in three places:
the learner rating in the generation prompt's recent history, the selection
of concepts for reinforcement, and the schedule's evidence of struggle.
Each section contributes one rating in its original place in history.
Existing AI grades, eligibility, window limits and difficulty locks still
apply. A correction alone supplies no new graded engineering work.

Preserve the input to existing grading, calibration, mastery, retention,
rung and level-suggestion decisions. Do not replay an earlier effect or
invalidate a captured plan. A later correction can influence the next
applicable read without another provider call on save.
