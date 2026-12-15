# Advancement evidence standards

**Status — Proposed for owner review.** CG-04 decision proposal after
[#972](https://github.com/hmccutchen/code-gym-rails/pull/972). Approval adopts
an evidence standard. Any change to eligibility, thresholds or stored effects
requires a subsequent implementation PR with its own acceptance criteria.
Separately approved breadth, assistance and descriptive-demand policies below
do not approve the remaining proposal.

## Purpose

A learner should be able to connect an offered difficulty increase to the
reasoning they demonstrated, the demand of the work and the help available.
The standard must distinguish improvement on one point from readiness for a
broader range of harder work. This proposal covers engineering practice in
Coding Gym and the claims its advancement offers may make.

## Decisions with separate meanings

| Decision or observation | Evidence it describes | Strongest supported claim |
|---|---|---|
| Finding-specific improvement | Verified reasoning tied to the original criterion and later answer | The learner addressed this point in the recorded context. |
| Concept mastery state | Existing `ConceptMastery` reconciliation and retention records | Internal practice and retention policy can use this evidence. |
| Held concept rung | `RungLedger`'s reviewed normal-demand results and co-favourable ratings | The learner's recorded work supports this concept standing under the existing rule. |
| Per-kind difficulty offer | `LevelSuggestion`'s current-rung result window | The learner may choose a harder opportunity for this kind. |
| Overall track-change offer | Future breadth and sustained next-level evidence | A broader in-app difficulty change may be offered once its approved standard is met. |

Keep these decisions distinct in storage, reasoning and learner wording.
Automatic workload size has its own capacity and safety policy. App evidence
supports claims about the recorded exercises and cannot establish professional
seniority or job readiness.

## Proposed evidence standard

An advancement explanation should identify the owned submitted work, frozen
answer, reviewed section, exercise date, rubric and relevant kind, concept and
bucket. It should preserve the requested rung, recorded artifact rung and
recorded demand or assistance context separately. Each cited result must be
recoverable from the original work through its existing ownership chain.

A specific improvement requires identifiable answer evidence for its reasoning.
A favourable broad-concept grade alone cannot settle a particular missed point.
Technically sound alternative reasoning can support the same criterion, even
when unrelated errors reduce the overall grade.

An immediate retry follows feedback and demonstrates cued application. A later
scheduled exercise can demonstrate application in its delivered context. The
exercise interval describes calendar dates. Retained understanding needs later
qualifying evidence under a defined retention policy. A transfer claim also
needs an observed change of context and evidence that the reasoning applies
there. These distinctions describe evidence and introduce no mastery hierarchy.

Generated demand and actual help are separate dimensions. `SectionDemand`
identifies reduced generated demand from easing or Guided support. A normal
stamp or Independent format alone cannot establish that an attempt was
unassisted. `SectionAids` records observed hint, reference and duck use; its
missing-history state remains unknown, and its records cannot establish the
absence of external help. Successful supported work can earn a factual small
win. Any stronger claim must name the assistance conditions the app can observe.

`DemandJudgment` provides a bounded model observation about the task. Its cited
public text, requested definition and artifact identity must still match before
use. The owner-approved [descriptive advancement policy](delivered-demand-observations.md#descriptive-advancement-policy--owner-approved-2026-12-15)
keeps every status outside upward eligibility and Apply decisions. Model output
and exact citations alone cannot establish a calibrated difficulty rating.
Status interpretations and future reconsideration conditions live in that policy.

Breadth should count distinct validated concept/bucket identities within the
actual eligibility window. Repetition of one identity increases observations of
that identity. Missing or invalid tags supply no breadth. An overall decision
also needs evidence across the kinds or capabilities it proposes to move;
evidence for one kind cannot fill another kind's requirement.

An unresolved objection makes the contested claim unsuitable as supporting
proof for a new advancement explanation. Preserve the original assessment and
objection, and seek corroboration from fresh work. A disputed point should be
handled at the claim and decision it affects; it supplies no automatic grade
replacement. Existing stored effects require an explicit compatibility decision
before any future reader changes eligibility.

Skipping practice, declining a suggestion or using optional teaching is a
learner choice. Advancement evidence should preserve that choice without a
performance penalty or added daily workload. Offers require deliberate
acceptance and respect current targets, locks, exclusions and opt-out settings.

## Current implementation and remaining gaps

| Authority | Current behavior | Gap before stronger advancement claims |
|---|---|---|
| `LevelSuggestion` and `Evidence` | Current-rung, current-rubric, normal-demand results use user-local date windows, per-date selection, freshness and cutoffs. `LevelSuggestion.breadth` describes the exact suggestion window. Existing constants own all numeric limits. A matching objection in an active window withholds that kind’s offer, and Apply rechecks shown windows under the owner lock. | Upward offers require two distinct kind-valid identities among AI-favourable results in their five-slot window (owner approval 2026-12-14). Apply reuses all existing direction-specific per-kind offer conditions under the owner lock; this adds no numerical policy. Upward offers additionally require one AI-favourable normal-demand result in the same five-slot window with completed assistance recording and no recorded in-app help (owner approval 2026-12-15); unknown recording cannot qualify. Observed-help and verified demand-status counts describe the exact offer window. Demand observations remain descriptive under the separately approved policy; remaining assistance policies remain prospective choices. |
| `RungLedger` | Groups each response’s eligible sections by concept, bucket and rung. Every section in that group needs co-favourable ratings. The latest observed day for each identity and rung determines its verdict. | It has its own historical semantics and does not apply the suggestion rubric, calendar window, recorded-help or objection policies. It does not establish retained understanding. |
| `ConceptMastery` | Reconciles daily evidence through existing receipts and owns retention policy. | A new advancement policy must specify its own use of those records while preserving reconciliation and existing receipts. |
| `CompetencyGate` | Combines kind-result, effort, completion and safety evidence for Automatic workload capacity. | Capacity is a separate decision from a difficulty or track-change offer. Its thresholds do not define a graduation standard. |
| `FindingReviewEvidence` and immediate attempts | Bind later reasoning to a finding, preserve support context and display dated comparisons. Progress withholds comparisons from contested sources. | Resolution and dated application provide finding evidence. They do not establish overall readiness or retained understanding. |
| `SectionAids` | Records observed in-app help for display alongside reviewed work and difficulty-suggestion evidence windows. | Upward offers require one AI-favourable normal-demand result with completed recording and no recorded in-app help in the existing window (approved 2026-12-15). Other progression policies remain open. Older records cannot supply assistance conditions retrospectively. |
| `DemandJudgment` | Uses the existing judge for single-snippet Application Code, Test File and Schema Review, ordinary Plan Review, Coding Challenge and corroborated Design Comparison. It binds optional observations to the final unchanged public task and requested definition. | Unsupported formats, edited tasks and historical work without captured evidence remain unverified. Observations remain descriptive under the approved policy; calibration is not established by contract coverage. |
| `ReviewObjection` | Preserves objections. Finding recommendations, recall objectives and Progress comparisons have specific contested-source readers. Automatic difficulty offers abstain on contested active windows, preserving result slots and rechecking stale Apply. | RungLedger retains its existing historical standings. A broader eligibility policy needs claim-level rules and historical-effect decisions. |

The existing numeric rules remain defined by their code and linked decisions.
The owner decisions below govern any replacement count, interval or threshold.

## Owner decisions required for enforcement

1. Per-kind upward breadth was approved on 2026-12-14: two kind-valid
   identities among AI-favourable results in the existing five-slot window,
   rechecked on Apply, preserving stored effects. See [Level suggestions](level-suggestions.md).
   Breadth for any overall track-change offer remains undecided.
2. Define how much qualifying work, over which window, with what freshness and
   later reapplication, supports an offer. Choose how same-day results and
   repeated scenarios contribute.
3. Upward assistance corroboration was approved on 2026-12-15: one same-window
   AI-favourable normal-demand result with completed recording and no recorded
   in-app help; unknown cannot qualify. See [Level suggestions](level-suggestions.md).
   Other assistance conditions and independence or transfer claims remain open.
4. Demand observations remain descriptive under the owner approval of
   2026-12-15. They cannot authorize or prevent an upward offer. See the
   [descriptive advancement policy](delivered-demand-observations.md#descriptive-advancement-policy--owner-approved-2026-12-15)
   for interpretation and separate future reconsideration conditions.
5. Define how a contested supporting claim affects a pending offer and whether
   fresh corroboration is sufficient. Decide explicitly how previously accepted
   moves and existing standings are treated.
6. Define how overall graduation preserves easier untargeted kinds, alongside
   explicit targets and locks. Keep the existing suggestion opt-out applicable.

These choices should be approved together with representative local evidence
cases. Fixture coverage describes supported behavior and supplies no production
usage or learning-effectiveness measurement.

## Acceptance criteria for subsequent implementation

- Repeated-concept and varied-concept fixtures produce distinct breadth under
  the approved policy. Missing identities contribute no fabricated breadth.
- Tests pin each approved boundary at one below, exactly at and one above its
  threshold. They also cover date edges in the learner's zone, current rung,
  cutoff, stale results, duplicates and partial or ungradable reviews.
- Guided, eased, normal-demand, observed-help and unknown-help cases retain
  separate eligibility and wording. A stronger claim cites its actual support
  and context evidence.
- Matching, mismatching, uncertain, absent, malformed and stale-artifact demand
  observations follow the approved policy. Unsupported formats stay explicit.
- A contested cited claim cannot silently supply new proof. Fresh corroborating
  work can contribute under its own identity. Historical assessments, answers
  and objection provenance remain recoverable.
- Immediate success, recall correctness and finding resolution alone cannot
  satisfy a broader engineering advancement requirement. Retention and transfer
  claims require the corresponding approved evidence.
- Read calculations and previews preserve account ownership. Apply rechecks the
  offered move against current user state under existing locks and rejects stale
  tabs. Retry and worker redelivery preserve one application of stored effects.
- Historical rows use compatibility readers with unknown fields represented
  explicitly. New readers preserve original submitted ratings, revision history,
  applied level events and mastery receipts. No backfill invents missing proof.
- Acceptance preserves easier kinds according to the approved rule, plus locks,
  explicit targets and opt-outs. Declining an offer preserves learner agency.

Each implementation PR should name which approved decisions it enforces, link
its evidence fixtures and update the living roadmap's dependencies. Schema and
compatible readers precede writers whenever new persistence is required.

## Related decisions

- [Level suggestions](level-suggestions.md)
- [Tracks and future graduation](tracks.md)
- [Progress concept standings](the-progress-page-shows-the-rung-each-concept-is-held-at.md)
- [Finding-specific practice](finding-specific-practice.md)
- [Delivered demand observations](delivered-demand-observations.md)
- [Daily mastery reconciliation](daily-mastery-reconciliation.md)
- [Post-review learner-rating revisions](post-review-self-rating-revisions.md)
