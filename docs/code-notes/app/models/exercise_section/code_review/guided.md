# app/models/exercise_section/code_review/guided.rb

`CodeReview::Guided` is Code Review's Guided mode for the single-file types
(application code, test file and schema review), built in CG-03.4 slice B.
`CodeReview` extends it, so each method answers as the kind's own class
method, as `BugHunt::KindHooks` does. It brings in
`ExerciseSection::SupportModes` and `GuidedSteps::Kind`, so Code Review
gets the same support variants, junior default, step boundary, answer
area, judge lines and grading lines as Pattern. The owner's answers of
2026-12-15 and 2026-12-16 are in
[Guided Code Review](../../../../../decisions/system-design-and-debugging.md#guided-code-review-cg-034).

## The steps: find, then choose

`STEP_ORDER` is the one statement of the steps: a written "where" step,
then a "consequence" choice and a "fix" choice. `STEPS` takes its step
count from it and passes it as the config's `step_order`, so the shared
generation lines, the schema example, the order check, the judge line and
the `code_review.parts_unusable` retry line are all built from it
(`guided_steps.md`). Step 1 is written: the learner says where the problem
is, and its rule says it never names the issue, points at a line or lists
candidate issues, since that would turn finding into recognizing. The
synthesis asks for the issue, why it matters and the fix in the learner's
own words. `STEPS_LINE` adds what the order can't say: no option quotes
the code, and each best option agrees with the planted key.

The steps cover the whole review by design, so the shared prompts leave
out "chosen to fit this exercise" and "must not add up to the full
review". `.guided_judge_line` adds to the shared line that the choice
steps (2 and 3) name the consequence and the fix by design, so only the
prose fields and step 1 must not name where the issue is; the step numbers
and prose fields come from `STEP_ORDER` and `.prose_fields`. The owner
chose this on 2026-12-16 ("shared step order").

When the page shows a Guided Code Review, steps 2 and 3 would hint at the
answer to step 1. Slice D shows them only once step 1 has an answer; see
the decision doc's slice D item.

A Guided section keeps its planted key (`issue`, `why_it_matters`, `fix`)
under `answer_key` beside the step keys in `answer_key.parts`
(`GuidedSteps::Kind#arrange_guided_steps!`). `CodeReview.arrange!` arranges
steps only for a section planned Guided, so an Independent section's key is
stored exactly as before. Every reader of the planted key goes through
`PlantedKey.read`, which leaves `parts` out; only the ingest cleaning step
reads the raw key, and `planted_key_readers_spec` holds that.

## Which formats can be guided

`.guided_format?(plan:)` answers before any other input to
`DailyPlan::SupportMode`. A Bug Hunt is never guided. A type the learner
chose (`variant_resolved`) can be guided only when it is one of
`STEPPED_MODES` on one file; a chosen multi-file or PR Review type makes the
section Independent until slice E. An automatic day can always be guided,
because the mode wins over the roll there: `CodeReview.select_delivery_variant`
runs after `SupportMode`, and for a Guided plan it returns `.stepped_roll`,
which keeps one file and skips the PR Review roll. Slice E gives multi-file
and PR Review steps of their own and removes the limit.

The automatic path relies on the roll landing only stepped modes, and the
demand exclusion names the same modes, so three lists must agree:
`STEPPED_MODES`, `DailyPlan::CODE_REVIEW_MODE_WEIGHTS`'s keys and the modes
`CodeReview.demand_supported?` accepts. One table spec in `guided_spec`
holds them equal.

## Dormant until slice D

`.guided_offered?` is false, so `.guided_format?` answers no for every
format and every live Code Review section is planned and stamped
Independent. Independent prompts, judging, review and grading read
exactly as they did, and every prompt snapshot stays byte for byte. Specs
reach the Guided path by stubbing `.guided_offered?`, or by passing
`support_modes:` to ingest and the prompt helpers directly, as CG-03.3 did
for Pattern and Architecture. Slice D turns it on and offers the Setup
control.

## Where Code Review routes for itself

`GuidedSteps::Kind#judge_task_for` and `#judge_guidance_for` don't call
`super`, so `CodeReview` routes each case itself: files to `MultiFile`, a
Guided section to the shared guided task and `#guided_judge_guidance`, and everything else
through `super` to `BugHunt::KindHooks`. `CodeReview.demand_supported?`
answers false for a Guided section, since demand observations describe
normal-demand work. Mastery, rung, level suggestions, recall and targeted
sections already leave out a Guided section through the shared
`mastery_evidence?` and `SectionDemand` rules, so they needed no change.

`.guided_grading_line` appends `GuidedSteps::Kind#guided_grading_sentence`
to Code Review's single-file grading note for a Guided section only.
