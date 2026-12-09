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

This release adds the table and its account-deletion declaration. Existing
applications continue reading the submitted rating. Deploy the schema
before enabling a revision writer. Once corrections exist, preserve the
table on application rollback.

## Reconciliation boundary

A grade retry and a mastery replay must be able to recover the inputs used
when the learner submitted. In particular, a completed review may already
have compacted its mastery operations. Appending a correction as another
review would count the same work twice. See
[Daily mastery reconciliation](daily-mastery-reconciliation.md).

The later learner-facing change must distinguish the submitted value from
the learner's latest correction. It must define which future planning
decisions use that correction and how to handle already-applied effects
before changing adaptation. The revision history by itself changes no
grade, mastery receipt, or planned exercise.
