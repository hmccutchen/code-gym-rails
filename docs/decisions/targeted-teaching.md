# Targeted teaching

CG-03 points a learner from a reviewed finding to the one piece of Learn
material that teaches the reasoning they missed, and gets ready to record
which help they used before submitting. CG-03.1 added the link, changed
when a follow-up hides a finding, and shipped a dormant column. CG-03.2
records the help used in that column and names it on the finding result.
CG-03.3 gives more kinds a Guided mode; its plan is in
[Guided steps for more kinds](system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033).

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

## The column

`AddSectionAidsToDailyResponses` added `daily_responses.section_aids`
(non-null jsonb, default `{}`) in CG-03.1, and nothing read or wrote it
there. CG-03.2 writes it after that migration ran on web and worker (see
"Recording the help used" below). Its `down` refuses once any row holds an
aid, so the migration can no longer be reverted after the first saved aid or
the first submit, whichever comes first. Code can still roll back to CG-03.1,
which ignores the column, and the column's default lets older code insert
rows. `.claude/rules/deployment.md` lists the gate.

## Recording the help used (CG-03.2)

**The shape.** Per section, the stored value is
`{"sections": {"pattern": {"hint": true, "reference": true, "duck_turns": 2, "duck_cleared": 1}}, "recorded": true}`.
A draft holds only `hint` and `reference`. Submit adds the Duck counts and
`recorded: true`. `SectionAids` reads and builds it
(`docs/code-notes/app/models/section_aids.md`).

**Who writes what.** The page reports which of the two aids a learner opened.
The server never accepts a Duck count from the page: it counts them itself
under `DailyExercise#with_response_locked` at submit
(`DailyExercise#duck_use_by_section`), from the stored Duck thread.

**Add-only.** A save adds the aids it carries and never removes one. The page
sends whatever it has seen open since it loaded, and a reload starts that list
empty, so removing on omission would erase real use. Only `hint` and
`reference` tokens for the exercise's active sections pass; anything else is
dropped. The server doesn't check that the hint or reference was available to
open. The allowlist and the page's markup are enough for this prototype.

**When the record freezes.** Aids ride along with the next autosave, rating
save, readiness check or submit, and are written before submit only. A
readiness check posts aids and writes nothing. A submit with no help stores
`{"sections": {}, "recorded": true}`. Once a response is submitted, its aids
never change.

**What counts as opened.** An opened hint, an opened concept reference, or
Duck use. A reference the page rendered open on first exposure counts only
once the learner closes and reopens it (Q1-a). The architecture section's own
"Reference" disclosure is part of the exercise and doesn't count (Q4-a).
Guided Debugging's inline stage hints aren't recorded.

**What the Duck count can't say.** `duck_turns` counts the user turns still
stored, and `duck_cleared` counts the clears that emptied turns, so the
number of questions is at least the turns. Both are stored; the wording names
no number (Q3-a).

**The wording.** The finding result adds one sentence, such as "Before
submitting, you opened the hint and asked the thinking partner." It uses
`to_sentence`, so three aids read "opened the hint, opened the concept
reference, and asked the thinking partner." Learner-facing copy calls the Duck
"the thinking partner" and the app "Coding Gym", as the rest of the copy does.
The sentence never says "on your own". A recorded row with no help for that
section shows no sentence (Q2-a), because a reload, a tab closed offline or a
second tab can lose an aid. A row with no record shows "Coding Gym didn't
record the help used for this answer." That wording claims no date, so it
stays true for a row saved before recording began, a row submitted while code
was rolled back, and a stored value that can't be read. Older rows aren't
backfilled.

**D1 holds.** `FindingReviewEvidence.for` adds the aids to the evidence for
display. `effect`, `record!`, grading, mastery, planning and prompts never
read them (`section_aids_isolation_spec`). The level-suggestion evidence
projection also reads normalized help for its card’s descriptive window counts.
The approved upward-offer corroboration rule uses that normalized record
(`level-suggestions.md`, Recorded assistance corroboration for upward offers).
Persisted suggestion summaries remain unchanged.

**Known under-recording.** There is no save on toggle (Q6). A help opened
after the last save is lost if the learner reloads, closes the tab or
navigates away before another save or the submit. The device's draft copy
holds no aids, so a tab closed offline loses them. Help opened in one tab is
lost if another tab submits the day. Start over and regeneration destroy the
response and move the draft scope, so the record starts empty and the Duck
thread from before reads as unused: the record covers help used since the
last Start over or regeneration. This is accepted, since help never changes a
finding's outcome (D1).

**Rollback floor.** The first saved aid or the first submit after deploy,
whichever comes first, makes the migration's `down` refuse. Code can still
roll back to CG-03.1.

**Privacy.** The privacy notice is unchanged (Q5-b).

## Owner decisions, 2026-12-11

- **D1:** help used before submitting still counts as the learner's own work;
  the review only labels it.
- **D2:** CG-03.2 records three kinds of help: an opened hint, an opened
  reference, and Duck use.
- **D3:** a follow-up no longer hides a finding; only a formal objection
  does.
- **D4:** extending Guided mode to more kinds is deferred.
  CG-03.3 later took it up for Pattern and Architecture, and CG-03.4 for
  Code Review; see
  [Guided steps for more kinds](system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033)
  and [Guided Code Review](system-design-and-debugging.md#guided-code-review-cg-034).

## Owner decisions, 2026-12-12

- **Q1-a:** a concept reference the page opened by itself counts only once
  the learner closes and reopens it.
- **Q2-a:** a recorded row with no help for the section shows no sentence.
- **Q3-a:** the Duck wording carries no number; both turns and clears are
  stored.
- **Q4-a:** the architecture section's own reference doesn't count.
- **Q5-b:** the privacy copy is unchanged.
- **Q6:** a toggle never triggers a save.
