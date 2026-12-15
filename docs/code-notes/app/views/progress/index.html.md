# app/views/progress/index.html.erb

## Layout

The page is a `.card-page` (`phone_cards.css`) and calls `wide_page`. On a
phone the legend and each group are full-width cards that run to the safe
area, 16px apart. From 600 to 899px they take the container's full width. At
900px and wider the page's sheet puts the groups two across. Every rule lives
in `pages/progress.css` (`docs/code-notes/app/assets/stylesheets/pages/progress.md`),
linked by `page_stylesheet "progress"`, with the desktop rules last.

`.progress-head` holds the title and the intro, so the card page's 16px gap
doesn't fall between them.

## The legend

The legend is a `details.card`, the collapsible card Settings uses, closed by
default at every width. Open, its 7 entries are a grid: one column on a
phone, two from 600px, four at 900px and wider. On a phone it was taller
than the screen, ahead of the first group.

The note stays outside the disclosure, always visible. The Progress decision
doc relies on it: the page claims no rung is exact because the note says a
rating can still nudge an unlocked section.

## Buckets and groups

A bucket is `.progress-bucket`, not Learn's `.learn-bucket`, so a change to
Learn's layout doesn't reach this page. Each bucket renders through
`progress/_bucket`. A bucket with more than one group also has
`.progress-bucket-grouped` and a heading. A single-group bucket has neither:
its one disclosure takes the bucket's name, as Learn shows it flat.
`.progress-groups` wraps a bucket's disclosures.

## Families

Buckets are grouped by capability family, using
`ExerciseSection::Families.for_bucket`: the families of the offered kinds that
record into the bucket, which `ConceptBucket.records_into?` decides. The
controller wraps each bucket in `ProgressController::Bucket`, a `Data` value
read through `#key`, `#groups`, `#families`, `#shared?` and `#family`, and
splits them in two. The split stays on the controller, since only this page
uses it (owner decision, 2026-12-11):

- A shared bucket, one whose concepts come from kinds in more than one family
  (the language buckets today), comes first, in `.progress-shared`, with no
  family heading. Its heading is an `h2`, and a "Comes up in" line names its
  families with `to_sentence`, in menu order.
- Every other bucket sits under its one family, in a `section.progress-family`
  with the family's name as an `h2`. A grouped bucket's heading there is an
  `h3`, so heading levels never skip. `ExerciseSection::Families.group` puts the
  families in menu order and leaves out a family that owns no bucket, which is
  why Code Review, whose kinds all record under the language, has no heading.

A bucket with no family raises in `.group`, since every bucket on the page
comes from an offered kind.

Each group summary is at least 48px tall, each concept row 48px, and each
concept link 44px, at every width (`docs/decisions/desktop-layout.md`). The
link fills the row up to the standing word, so most of the row is the target.

## Group bar

Each group gets one bar, with segment widths set by count. The bars are the
at-a-glance reading, so the concept list below them stays quiet.

## Finding-specific practice

A verified cued application can appear even when the learner has no scheduled practice. The dated links open the original review and the same immediate attempt, so the learner can read either quoted answer in context.

For a scheduled application, the result shows the original and later answer excerpts, records the support used, and links both reviews with their exercise dates. The second link gives the number of calendar days between exercises. A disputed original claim removes the comparison from Progress. The historical result stays with the reviewed work.

The Recent exercise levels disclosure reads `PracticeLevelEvidence`, links
to the owner’s reviewed work and labels the plan and artifact levels separately.
It stays closed until the learner opens it.

The saved support mode and practice adjustment have separate labels. Reduced
demand uses `SectionDemand` and does not substitute for either recorded stamp.

A reviewed task can show an optional judge observation about its required reasoning. `DemandJudgment` revalidates the public task, captured level and definition before Progress shows the status, explanation and cited public text. The existing reviewed-work projection supplies all three together. Uncertain observations show their reason without a quote; Rails escapes both fields. Missing historical or invalidated observations produce no additional lines.

## Historical evidence context

Source details remain inside existing Progress group disclosures, preserving a
compact primary view on mobile. The ledger owns source selection and the
contextual reader supplies kind/date/rung, recorded support/help and matched
objections. Helpers format facts only. Historical standings remain unchanged;
no confidence or automatic retention/transfer interpretation is added.
