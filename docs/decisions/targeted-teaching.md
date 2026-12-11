# Targeted teaching

CG-03 points a learner from a reviewed finding to the one piece of Learn
material that teaches the reasoning they missed, and gets ready to record
which help they used before submitting. CG-03.1, this release, adds the
link, changes when a follow-up hides a finding, and ships a dormant column.
CG-03.2 records the help used. CG-03.3, Guided mode for more kinds, is
deferred.

## One resource for each finding

`FindingResource.for(source:, user:, shown_concepts:)` returns one resource
or nothing. A hand-written table, `FindingResource::CANDIDATES`, gives every
`FindingCriterion` id an ordered list of candidates:

- a section of a hand-written lesson (`LearnLessons`), linked at the
  section's heading anchor;
- a concept page in the source's own bucket;
- a recognition guide, linked at its block on the Learn index.

The first candidate that is available and not already shown wins. A lesson
section is available while the lesson has that heading. A concept is
available when the learner's language serves the source's bucket and the
bucket's vocabulary holds the concept. A recognition group is available when
`RecognitionGuide::GROUP_KEYS` holds it and the Learn index draws its block
for a served bucket. No `RecognitionGuide` row is read, so the link works
before the guide is written: the block lists the group's concepts either way.

"Already shown" means the concept and bucket the review's short version
renders for the same section (`ReviewHelper#review_short_version`). A
concept the review already opened is skipped, and the next candidate is
used. When no candidate qualifies, no line is drawn.

The table lives in code, not in a prompt, and the choice makes no provider
call and no database read. Specs fail when a criterion has no row, when a
row names a lesson heading, concept or recognition group that doesn't exist,
and when anything in the models, services, jobs, prompts or clients other
than `FindingResource` itself names it. The current table is in
`docs/code-notes/app/models/finding_resource.md`.

The order in each row favors the most specific page. A Code Review or Coding
Challenge finding points first at its own concept page, falling back to a
lesson section or a wider concept when the review's short version already
shows it. A Plan Review finding points first at the "Read in passes"
section, since the plan's behavior change is found by reading callers. A
System Design or Debugging finding points at the section of that kind's
reasoning guide that matches the criterion, with the kind's recognition
guide as the last fallback.

## Where the link appears

The line reads "Learn the approach:" followed by the link. It appears in the
finding block under a reviewed section on Today and History, and in the same
block on Progress, at most once per finding. It also appears on an immediate
attempt's page while the attempt is ready, before the learner answers, since
that attempt is cued practice the learner chose right after the review. Once
the answer is submitted, the line is gone.

## The spoiler rule

Today's unsubmitted page never shows the line for a section that serves a
scheduled finding. That exercise keeps its target private until review, and
the finding block only renders on a reviewed section, so the line can't reach
it. A request spec checks that the unsubmitted page carries neither the line
nor the lesson anchor.

## A follow-up no longer hides a finding (D3)

Before this release, `FindingSource` dropped a finding whenever its section
had any review follow-up, because the stored turns have no way to say a
question was resolved. A learner asking "why?" lost the choice to practice
the point. Now only a formal objection to the original miss holds the finding
back (`FindingSource#contested?`, through `ReviewObjection.contested_indexes`).
`RecallObjectives` still leaves out a reinforcement objective whose source
section has a follow-up, as it did before; that rule now sits in
`RecallObjectives` itself.

## The dormant column

`AddSectionAidsToDailyResponses` adds `daily_responses.section_aids`
(non-null jsonb, default `{}`). Nothing reads or writes it in CG-03.1. CG-03.2
writes it after this migration has run on web and worker: per section, the
hint, reference and Duck use before submission. Its `down` refuses once any
row is non-empty, so after CG-03.2 writes a value the rollback floor is
CG-03.2's code. `.claude/rules/deployment.md` lists the gate.

## Owner decisions, 2026-12-11

- **D1:** help used before submitting still counts as the learner's own work;
  the review only labels it.
- **D2:** CG-03.2 records three kinds of help: an opened hint, an opened
  reference, and Duck use.
- **D3:** a follow-up no longer hides a finding; only a formal objection
  does.
- **D4:** extending Guided mode to more kinds is deferred.
