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

`STEPS` asks for exactly three steps and a synthesis. Step 1 is written:
the learner says where the problem is, and no step lists candidate issues,
since that would turn finding into recognizing. Step 2 is a choice about
the consequence and step 3 a choice about the fix. The synthesis asks for
the issue, why it matters and the fix in the learner's own words.
`STEPS_LINE` says this to the provider after the shared guidance.
`GuidedSteps.usable?` checks counts and lengths but not order, so
`.guided_unusable_reason` adds the order check: a first step that offers
options, or a later step that offers none, is refused as `parts_unusable`
with a message naming the step. `RetryReasons` names both causes in the
`code_review.parts_unusable` line.

A Guided section keeps its planted key (`issue`, `why_it_matters`, `fix`)
under `answer_key` beside the step keys in `answer_key.parts`
(`GuidedSteps::Kind#arrange_guided_steps!`). `CodeReview.arrange!` arranges
steps only for a section planned Guided, so an Independent section's key is
stored exactly as before. Every reader of the planted key goes through
`PlantedKey.read`, which leaves `parts` out.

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
Guided section to the shared guided task and lines, and everything else
through `super` to `BugHunt::KindHooks`. `CodeReview.demand_supported?`
answers false for a Guided section, since demand observations describe
normal-demand work. Mastery, rung, level suggestions, recall and targeted
sections already leave out a Guided section through the shared
`mastery_evidence?` and `SectionDemand` rules, so they needed no change.

`.guided_grading_line` appends `GuidedSteps::Kind#guided_grading_sentence`
to Code Review's single-file grading note for a Guided section only.
