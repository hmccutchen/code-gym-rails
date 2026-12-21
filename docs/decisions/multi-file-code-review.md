# Multi-file code review

`code_review` can show 2–3 files from one change, instead of one snippet, at
higher rungs. The flaw is one planted interaction: what a change in one file
breaks in another. This replaces the separate `change_review` kind that
`docs/change-review-spec-2026-10-27.md` proposed. That kind was never built.

## What the owner decided (2026-10-29)

- **A shape of `code_review`, not a new kind.** Rotation, the swap sheet and
  Setup's Exercise mix are untouched. Each mode (`application_code`,
  `test_file`, `schema_review`) has a multi-file shape, and keeps its own
  concept vocabulary and artifact. `RealSource` excerpts stay single-file.
- **The rung sets the file count** (`CodeReview.file_range`): `junior` 1,
  `mid_level` 2, `senior` and `principal_engineer` 2–3. Each day,
  `DailyPlan` rolls whether multi-file is allowed
  (`CODE_REVIEW_FILE_WEIGHTS`), and a `RealSource` day is always single-file.
  `DailyPlan` still reads no `KindDifficulty`. The rung turns the roll into a
  count where the draft is built.
- **Enforced at the boundary.** `ExerciseDraft` hands ingest the same range the
  prompt asked for, and `CodeReview.reject_unusable!` refuses a section
  outside it, with its own refusal codes and retry lines.
- **Caps:** 15 shown lines a file, and 40 in total, the same
  `MAX_SNIPPET_LINES` a single snippet has. Both are counted with
  `ExerciseSection.shown_lines` after formatting. A section past a cap is
  refused, never cut, since cutting could remove the flaw.
- **Changed lines** are quoted by the provider and resolved to line numbers
  after formatting through `KeyQuote`, since formatting can move lines. A
  quote that matches several lines, or none, is dropped rather than guessed.
  The numbers go in `file_N_changed_lines` and the quotes stay in
  `file_N_changed`, so the check gives the same result if it runs again
  (#623). The judge sees only the numbers, which are what the page marks
  (#625). Every prompt, the judge's included, shows a file's code with its
  lines numbered, so a model finds a changed line by its number rather than
  by counting (#630). The page numbers each file's lines in a gutter the
  same way, so a review or the duck that cites a line number points at a
  line the engineer can see, and the grader and duck prompts say the
  `N | ` prefix is not code, so it never reaches `improved_code` (#634).
  The improved code stays one string, and for a multi-file section the
  grader starts each changed file's part with a `File: <path>` line, so the
  engineer can tell which file each part replaces (#638). A per-file
  `{ path, code }` shape was the alternative; it would need a new review
  shape, its parsing and every reader of `improved_code` changed, for a
  label the line already gives.
- **One matcher.** `KeyQuote` holds the quote-matching rule for stored keys
  and changed lines alike. It keeps the stored keys rule (all whitespace
  ignored) and adds the comma and JavaScript rules that undo the formatters'
  rewrites. Those rules mostly let more quotes match, but not always: a
  JavaScript quote that stops just before an arrow, such as
  `done = (order)` against `const done = (order) => order.paid;`, now
  misses (`docs/code-notes/app/models/key_quote.md`).
- **No diagram** on a multi-file section, and the judge solve stays off.

## Launch, revised (owner's decision, 2026-10-31)

The owner decided to put multi-file `code_review` live before keyed grading
(stored answer keys PR 2), with guards, instead of waiting for it. That
replaces the earlier "launch B waits for PR 2" order.

- **Launch A (built, #622):** rendering, caps, refusal codes and generation,
  with `CODE_REVIEW_FILE_WEIGHTS = { single: 1.0, multi: 0.0 }`.
- **Live with guards (built, 2026-11-04):** one PR that turns the mode on at
  `{ single: 0.75, multi: 0.25 }`, with:
  - **the key stored from the first multi-file day,** unread by the grader
    until PR 2, as PR 1 did for single-file keys (below)
  - **the judge paragraph** for sections with files: solve the section
    first, reject it when one file alone shows the problem or it is an
    exploit, and never change a path, a file's code or the changed lines
  - **a multi-file grading note that works without a key** (below)
  - **the read-only split script** (below)
  - **multi-file days kept out of PR 2's samples** (below)
  - **the section judge's token cap re-measured** a few weeks after the mode
    goes live: the owner re-runs the read-only `judge_section` usage query
    from #639, since every reply behind `JUDGE_MEASURED_MAX_OUTPUT_TOKENS`
    came from a single-file section, and a reply past a third of
    `JUDGE_MAX_TOKENS` sends the cap back to the owner
  The judge is one of the guards, so a section with files never ships
  without it (owner's decision, 2026-11-04, as for `bug_hunt`): every set is
  judged, and a
  section with files whose judge call fails is dropped
  (`CodeReview.ships_unjudged?`), which costs that day its `code_review`.
  The split script also gives `bug_hunt` sections a row of their own, since
  they are not mastery evidence and would blur the single-file figures the
  multi-file ones are compared with. `FakeService` answers a prompt that asks
  for files with a canned two-file section, so a local day that rolls
  multi-file still has a `code_review`.
- **With PR 2:** the grader reads multi-file keys too, the refusal rule for a
  failed multi-file key joins, a multi-file calibration fixture is added, and
  the early grades are compared with keyed ones (below).

At `mid_level` and above, 0.25 makes about 19% of automatic Ruby `code_review`
days multi-file and 25% of automatic JavaScript days. `RealSource` keeps about
a quarter of Ruby days single, so a quarter of the remaining Ruby days
and of every JavaScript day roll multi. A `bug_hunt`, which a learner now gets
only by naming it in Add (`docs/decisions/bug-hunt.md`), is always
single-file. From 2026-11-05 to 2026-12-09 every weekend `code_review` was a
`bug_hunt`, so these shares held for weekdays only. While
`bug_hunt` was a 20% weekday roll, the weekday figures were about 15% and 20%. A `junior` rung's range is
one file, so a junior day stays single-file whatever the roll. Setting the
weight back to `multi: 0.0` turns the mode off for new days.

### The stored multi-file key

- **Shape:** the single-file three (`issue`, `why_it_matters`, `fix`), plus
  `files` (2 or more of the section's paths) and `evidence` (2 to 4 entries,
  each a `file` from `files` and a `quote` copied from that file, covering
  at least 2 files). Every text is under `PlantedKey::MAX_LENGTH`.
- **A key that fails is dropped and the section is kept,** not refused,
  until PR 2. Ingest notes the reason, and `[planted_key]` logs it with no
  key text and a new `code_review_files=single|multi` field:
  - `missing`: no key, or a text field unusable
  - `too_long`: a field or evidence quote past `PlantedKey::MAX_LENGTH`
  - `files_unmatched`: `files` names fewer than 2 of the section's paths
  - `evidence_unlocated`: fewer than 2 evidence quotes found in their own
    file with `KeyQuote.find`, or the ones found cover only one file. A
    quote needs 12 non-whitespace characters, since it is searched in a
    whole file.
- **Counted** by the split script, by reason, so the owner sees how often a
  multi-file key fails before PR 2 decides whether a failure refuses the
  section.
- **The refusal rule joins with PR 2:** from then on a multi-file section
  whose key fails is refused (`answer_key_unusable`), since without a key the
  grader has to guess which interaction was planted.

### The grading note without a key

Until PR 2, the multi-file note grades on the code alone: full credit goes to
an answer that names the interaction across files that breaks, both sides of
it, and a fix that touches the right file or files. A finding confined to one
file earns credit only as far as it goes. The changed lines tell the grader
where the change is, never where the flaw is. The `improved_code` line
(#638, in `.improved_code_instruction` since #642) is unchanged. PR 2 adds
the keyed wording beside it.

### The split script

`script/split_code_review_results.rb` is read-only and runs only with the
owner's approval of each query. It prints counts by shape (single or multi)
and rung: reviewed results and their ratings, and multi-file key notes by
reason. Saved output stays outside the repository and is deleted after use.

### Kept out of PR 2's samples

- **The quote check** counts only single-file lines, so a multi-file key,
  which quotes whole files, doesn't change the single-file threshold. A
  single-file line is one with `code_review_files=single`, or one written
  before the launch, which has no such field; the lines already counted
  toward the first 10 stay counted.
- **PR 2's measuring step** exports and regrades single-file sections only
  (`--keyed-only` gains a single-file filter). Multi-file sections get their
  own comparison, below.

### Regrading the early multi-file grades once PR 2 is on

The early grades rest on the note without a key, and they already count as
`code_review` evidence. Once PR 2 grades multi-file sections with their
keys, a read-only comparison checks them:

1. **Export,** with the owner's approval: reviewed multi-file sections whose
   key was stored, each with its stored review rating, its answer and its
   key, read-only, saved outside the repository. Sections whose key failed
   can't be compared, and the export reports how many.
2. **Regrade on the PR 2 branch,** on the owner's machine with the owner's
   key and the call count and cost approved first: each section 5 times
   with its key and 5 times without (today's note), so the run-to-run spread
   of the unkeyed grader is known.
3. **Compare, in counts:** how many sections' typical keyed rating differs
   from the stored rating, and in which direction, beyond the unkeyed
   spread. The stored rating is one draw from an older prompt, so the
   unkeyed regrade is the fair baseline beside it. At least 3 sections
   differing in the same direction is systematic.
4. **Nothing is rewritten.** A reviewed response is frozen evidence, so a
   systematic difference goes to the owner, who decides whether the early
   multi-file results stay in the evidence. Taking them out would need its
   own change.
5. **Delete the export.** Only the counts are recorded.

## Rating evidence, from the multi-file launch on

Multi-file sections count as `code_review` evidence at their rung, like any
other, for the competency gate and level suggestions. Ratings at
`mid_level` and above are expected to dip, because the rung now asks for more.
That is the rung working, not a change to what a rating means, so
`RUBRIC_VERSION` stays at 1 and no evidence is reset.

Until PR 2 those ratings come from the note without a key, so they rest on
the grader's own reading of the files; the comparison above checks them once
keys are read.

After the launch the owner may see a suggestion to step `code_review` back a
level, or a day that grows more slowly. That is the expected effect of the
harder rung. Setting the weight back to `multi: 0.0` reverses it for new days.
Results already reviewed stay in the evidence and drop out of the suggestion
window as new ones arrive.

Results don't record the shape; a section's file fields do. If multi-file
sections at a rung rate well below single-file ones at the same rung, the
owner lowers the weight or narrows the rungs before anything else changes.
With one account that comparison is a direction, not a verdict.

## Authentic PR Review foundation

PR Review is a regular Code Review variation. It reuses two numbered
excerpts and the existing changed-line matcher for Ruby/Rails exercises at
every level. It requires a bounded scenario, one to three short requirements,
and two parseable Ruby files at relative application paths. At least one
changed line must be marked, and each supplied changed-line quote must
resolve. The existing trusted `code_review_mode` selects the variant. Code
Review owns its eligibility, reserved fields, and `review_variant: "pr_review"`
stamp. Ingest checks that the review has an active slot before validation and
applies the stamp only to a surviving review.

Other Code Review modes strip provider-supplied variant fields. A PR Review
can share a day with other sections.

Once delivered, valid PR Review results enter ordinary Code Review
progression from day one. Existing mastery, exposure, retention, workload,
and level rules apply. Review the grading after real use via
[#851](https://github.com/hmccutchen/code-gym-rails/issues/851).

### Every level (2026-12-10)

PR Review first ran only at `mid_level`, pending the quality check in #851.
On 2026-12-10 the owner opened it to every level in
`KindDifficulty::LEVELS` without waiting for that check. The owner is the
only user and will give feedback from real use, so #851's validation now
follows real use instead of gating it. JavaScript stays out until its own
file-path and parse check exists.

- **Two files at every level.** PR Review's file range is its own
  `PrReview::FILE_RANGE`, never the level's `MULTI_FILE_RANGES` entry, so a
  junior or senior PR Review is still two files.
  `CodeReview.file_range(files:, rung:, mode:)` answers it for the mode.
- **The level sets the depth in generation.** `PrReview::RUNG_GUIDANCE`
  gives each level its own expectation through the kind's
  `difficulty_definition`, which reaches the generation prompt. The
  mid-level line is the one PR Review always had. The judge and grading
  get only the level's name, so their mid-level prompts stay byte for byte
  what they were. Whether they should also see the expectation is open in
  #851, to be settled after the owner's use.
- **The judge reviews at the section's level.** Its system prompt names the
  rung the judge is handed ("a junior", "a mid-level", "a senior", "a
  principal" Ruby/Rails engineer).
- **Grading reads the stored `pitched_at`.** A section at any level is
  gradable, and the grading request names that level. A section with no
  known level is reported as ungradable.

The mid-level generation, judge and grading prompts are byte for byte what
they were; prompt snapshots for every level hold that.

- **A Code Review finding takes the day's Code Review format when it is
  planted (revised 2026-12-21).** A finding needs one application code
  file with no `RealSource` excerpt (`CodeReview.finding_host?`). Until
  2026-12-21 an automatic learner's finding waited for a day whose roll
  landed that format, so a PR Review, test file, schema review, multi-file
  or excerpt roll kept it waiting at every level. The owner decided on
  2026-12-21 (CG-07.3) that Automatic gets the treatment a standing type
  already had: on the day `DailyPlan::FindingOpportunity` plants a Code
  Review finding, the automatic roll gives way to
  `CodeReview.finding_host_fields`, and no PR Review is rolled for that
  section. Owed maintenance goes ahead of the finding, in the day's roll,
  only when that roll can serve it: a schema review roll can serve an owed
  check on a data-modeling concept but not one on memoization. A check the
  day's format can't host never holds the finding back; the finding is
  planted and the check stays owed for a later Code Review day. The same
  rule holds for a standing type. Nothing else about the choice changes: a
  type chosen in Add still wins, and a finding that no host can take still
  waits. On a finding day an
  automatic learner sees fewer test file, schema, PR Review and multi-file
  exercises; the cap of three accepted findings bounds that.

### Generation and blind judgment

A trusted plan carries one private case target for generation and retries.
The target never enters plan notes or the section's public fields. Both case
classes get the same question and artifact shape. Ingest requires a matching
private `answer_key` with a bounded reason, one or two exact code lines
from the formatted excerpts, and the expected and observed outcomes for
a particular requirement. Other sections keep their existing key rules.

The blind judge receives only the public intent, requirements, question,
and numbered excerpts. It can reject insufficient context or a material
ambiguity. A keep requires a supported classification that agrees with the
key on the case. For a blocker, the requirement number and at least one
evidence line must also agree. An acceptable keep agrees on the case alone,
whatever requirement it names. The judge's expected and observed outcomes
must be well formed but are not compared with the key's or with each other,
since paid reruns found the judge wording one result two ways (owner,
2026-12-16 and 2026-12-17; see `docs/decisions/system-design-and-debugging.md`,
"PR Review judge agreement" and "PR Review judge's own results"). Only the
key must give identical outcomes for an acceptable case and different ones
for a blocker. This
conservative check can reject two descriptions of the same blocker if
they cite different lines. Semantic accuracy still requires human evaluation. A prose edit requires a fresh blind keep before it can ship. Sets with PR
Review share one edit confirmation across sections, including retries.
Disagreement uses the existing retry budget, and an unavailable judge
cannot let the artifact through. Judge explanations and the private key
stay out of generation diagnostics.

### Daily delivery and grading

After the ordinary plan and its difficulty are captured, eligible generated
Ruby/Rails application-code slots at any level draw ordinary Code Review
60% of the time and PR Review 40% of the time. The PR Review draw splits
acceptable and flawed targets equally. Curated excerpts and other modes
retain their existing selection. The variant uses the same slot, assignments,
and progression rules.

When a learner explicitly selects Authentic PR Review in Add, the selection
fixes the format before the planner assigns a concept. The generator draws
only the private case. The existing eligibility, blind judge, retry budget
and grading contract apply. See [On-demand exercise additions](on-demand-exercise-additions.md#named-variants).

Today and History present the intent, requirements, and two existing code
panels. The learner uses one autosaved field to explain the behavior and file
interaction, state a disposition, and support it with evidence. The overall
rubric accepts concise answers. Feedback covers comprehension, evidence, and
disposition qualitatively in Today, History, and review email.

Only the grading request for the submitted PR Review receives the case
and grounded code citations from its validated private key. Generated
rationale and recorded outcomes stay out of the request. Ungradable
feedback carries no rating, retention skip, or workload completion result. Malformed provider replies
use the existing retry path. Grade relevance and fairness after real use
are tracked in [#851](https://github.com/hmccutchen/code-gym-rails/issues/851).
