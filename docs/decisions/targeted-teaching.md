# Targeted teaching

CG-03 points a learner from a reviewed finding to the one piece of Learn
material that teaches the reasoning they missed, and gets ready to record
which help they used before submitting. CG-03.1, this release, adds the
link, changes when a follow-up hides a finding, and ships a dormant column.
CG-03.2 records the help used. CG-03.3, Guided mode for more kinds, is
deferred.

## One resource for each finding

`FindingResource.for(criterion:, bucket:, language:, written:, shown:)`
takes plain values and returns one resource or nothing. A hand-written table, `FindingResource::CANDIDATES`, gives every
`FindingCriterion` id an ordered list of candidates:

- a section of a hand-written lesson (`LearnLessons`), linked at the
  section's heading anchor;
- a concept page in the source's own bucket;
- a recognition guide, linked at its block on the Learn index.

The first candidate that is available and not already shown wins. A lesson
section is available while the lesson has that heading. A concept page is
available when the learner's language serves the source's bucket, the
bucket's vocabulary holds the concept, and the learner has a write-up for it
(a `ConceptReference` row). An unwritten concept page offers only a title and
a "Write guide" button, so it doesn't count as teaching the approach. A
recognition guide is available when its bucket is served and Learn's own
grouping draws its block: the resource walks `ConceptGroup.grouped` over the
bucket's vocabulary and keeps the block `RecognitionGuide.key_for` maps to
the candidate's group. No `RecognitionGuide` row is read, so the link works
before the guide is written: the block lists the group's concepts either way.

"Already shown" means any concept and bucket a short version renders
anywhere on that review (`ReviewHelper#review_short_version`, over every
section). A short version appears under the first qualifying section with
its concept, so a later section with the same concept would otherwise link
the page shown above it. A concept the review already opened is skipped, and
the next candidate is used. When no candidate qualifies, no line is drawn.

A row lists only candidates a real input can pick. A lesson section is
always available, so a row ends at its first lesson. The Coding Challenge row
ends with the recognition guide for silent correctness.

The table lives in code, not in a prompt, and the choice makes no provider
call and no database read; the helper reads the learner's written pairs once
per page and passes them in. Specs fail when a criterion has no row, when a
row names a lesson heading, concept or recognition group that doesn't exist,
when a row lists a candidate no input can pick, when a picked link doesn't
open or its anchor isn't on the page,
and when anything in the models, services, jobs, prompts or clients other
than `FindingResource` itself names it. The current table is in
`docs/code-notes/app/models/finding_resource.md`.

The order in each row favors the most specific page. A Code Review or Coding
Challenge finding points first at its own concept page, falling back to a
lesson section, a wider concept, or for Coding Challenge the silent
correctness recognition guide, when that page is unwritten or the review's
short version already shows it. On Today and History the short version shows
a written concept whenever the section has a finding, so the concept page
appears mostly on Progress and the attempt page. A Plan Review finding
points at the "Read in passes" section, since the plan's behavior change is
found by reading callers. A System Design or Debugging finding points at the
section of that kind's reasoning guide that matches the criterion.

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
Recall follows the same rule: `RecallObjectives` no longer leaves out a
reinforcement objective whose source section has a follow-up. With nothing
left to read it, `DailyResponse#review_follow_up_sections` and its preloads
are gone.

D3 also reaches findings saved before this release. A finding scheduled
earlier whose section later got a follow-up becomes eligible again at
deploy, in `scheduled_at` order.

## The dormant column

`AddSectionAidsToDailyResponses` adds `daily_responses.section_aids`
(non-null jsonb, default `{}`). Nothing reads or writes it in CG-03.1. CG-03.2
writes it after this migration has run on web and worker: per section, the
hint, reference and Duck use before submission. Its `down` refuses once any
row is non-empty, so after CG-03.2 writes a value the migration can no
longer be reverted. Code can still roll back to any release that ignores the
column: no code before CG-03.2 reads it, and the column's default lets older
code insert rows. `.claude/rules/deployment.md` lists the gate.

## Owner decisions, 2026-12-11

- **D1:** help used before submitting still counts as the learner's own work;
  the review only labels it.
- **D2:** CG-03.2 records three kinds of help: an opened hint, an opened
  reference, and Duck use.
- **D3:** a follow-up no longer hides a finding; only a formal objection
  does.
- **D4:** extending Guided mode to more kinds is deferred.
