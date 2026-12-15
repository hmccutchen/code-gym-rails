# LevelSuggestion

## Two meanings of "favourable"

`LevelSuggestion::Result#ai_favourable?` asks only whether the AI rated a
result solid or better. `ReviewedSectionResults.favourable?(…, bar:)`, which
the competency gate reads, asks for that and a favourable self-rating too.

The two rules differ because of who acts on them. The gate grows a day's
size with no one approving it, and the AI rating's calibration against the
stated level is unverified, so it waits until both ratings agree. A level
suggestion changes nothing until the person presses Apply, and the
self-rating still has its own say through the too-hard veto over the latest
three results. So the AI rating proposes alone, and the person's rating can
stop it.

The method was called `favourable?` until the rename from `TrackGraduation`.
It took a distinct name so the two rules cannot be mistaken for each other.

## Breadth projection

`.breadth` reuses the same private evidence filter as `.proposal` and `.summary`.
It returns a separate read value per shown kind, with distinct validated concept
counts, untagged result counts and the dates of the displayed window. Dashboard
loads `Evidence` once and supplies it to both projections. `Summary` remains the
persisted event contract.

`Result.contested` records a matched objection while preserving the original
rating and its position. `stale_steps?` reuses the same windows for an
owner-locked Apply check. Summary fields and historical event rows keep their
existing shape.

`Result.aids` carries the section’s normalized observed-help snapshot. The
upward predicate uses that snapshot for the approved completed-recording and
no-recorded-help corroboration condition. `Breadth.help` separately summarizes
the same window for display, keeping unknown recordings distinct from completed
recordings with no observed in-app aid. The counts do not determine eligibility,
and neither value changes the persisted `Summary` event contract.

The breadth read includes demand-status counts over exactly the same selected
results as dates and help. Optional missing statuses remain unverified. This
projection never changes proposal or strict event-summary calculations.

`successful_breadth?` selects AI-favourable entries from the existing upward
window and counts distinct kind-valid identities through `identities_for`,
shared with the display projection. `UPWARD_CONCEPTS` owns the approved minimum.
The locked Apply reader uses `eligible_step?` to call the same `up_step` or
`back_step` predicate as proposal creation, after checking current rung and
candidate availability. It uses current owner evidence and cutoffs. The
caller also checks the existing suggestion opt-out. It never compares with
the globally selected proposal: priority and rung grouping are presentation
choices. See Current eligibility when applying a shown move in
`level-suggestions.md`.


## Assistance corroboration

`up_step` requires an AI-favourable result with completed normalized assistance
recording and no recorded hint, reference or Duck use, including clears, within
the existing five-result window. Strict evidence already excludes reduced demand.
The corroborator need not supply concept breadth; that remains a separate rule.
`stale_steps?` reuses this predicate under the owner lock. Assistance carries
no score or rank. Existing SectionAids recording limits remain authoritative.
