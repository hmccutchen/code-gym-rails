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
is, and its rule says it never names, quotes or points at the line or
construct that holds the issue, and never lists candidate issues, since
that would turn finding into recognizing. This rule is the one place the
prompt states what step 1 must not do. The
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

Steps 2 and 3 would hint at the answer to step 1, so the config sets
`reveal_after_first` and they stay hidden until step 1 has an answer
(`guided_steps.md`, "Reveal after step 1").

`.guided_generation_guidance` ends with `#unpointed_line`, added in slice D:
the prose fields must not name, quote or point at the line or construct
with the issue. It covers the prose fields only, since step 1's own rule
already says the same of step 1. In the paid run the judge edited 17 of 30
Guided sections, almost always for that kind of leak. The line is built
from `.prose_fields` and the written step in `STEP_ORDER`, and only the
Guided prompt carries it, so Independent prompts are unchanged.

A Guided section keeps its planted key (`issue`, `why_it_matters`, `fix`)
under `answer_key` beside the step keys in `answer_key.parts`
(`GuidedSteps::Kind#arrange_guided_steps!`). `CodeReview.arrange!` arranges
steps only for a section planned Guided, so an Independent section's key is
stored exactly as before. Every reader of the planted key goes through
`PlantedKey.read`, which leaves `parts` out; only the ingest cleaning step
reads the raw key, and `planted_key_readers_spec` holds that.

## Multi-file steps (slice E, not offered yet)

A multi-file section keeps the same three steps and synthesis, worded for
files. `MULTI_FILE_STEP_ORDER` shares the two choice roles
(`CHOICE_ROLES`) and replaces step 1: it asks which file or files hold the
problem and where in them, and its rule says it never names, quotes or
points at the file, line or construct that holds the issue. Both "where"
roles come from `.where_role`, so the rule is written once with the thing
it must not point at (`SNIPPET_HOLDER` or `FILES_HOLDER`) filled in.
`MULTI_FILE_STEPS` is `STEPS` with that order and fit and miss bases about
how the files fit together; its shape, lengths and reveal are the same, so
the boundary, the stored keys, the page and the retry line read `STEPS`
for both formats.

`.steps_for(file_range:)` picks the config for a prompt and
`.steps_for_section` for a stored section, by whether it has files. The
generation guidance, judge lines and grading sentence take the config
they are given, and `HOLDERS` gives `#unpointed_line` the same holder as
step 1's rule. The multi-file prompt adds the guided lines after its own
key lines (`MultiFile.guidance`'s `guided:`), and its schema puts the steps
and synthesis before the answer key. The planted key keeps `files` and
`evidence` beside `answer_key.parts`. If step 1 names the file that holds
the problem, the judge catches it, as for a single file; ingest adds no
check (owner, 2026-12-16).

`.samples_shown?` asks the section's grading variant, when it has one,
whether the stored review carries a grade (`PrReview::Grading.graded?`).
A Guided PR Review's keyed options are shown after review only then. When
the grader's case disagrees with the key, `Grading.parse` stores
`Grading.unavailable`, which says the app could not trust the key, so the
page does not show the key's choices or their unjudged reasons either; an
ungradable or skipped review shows none for the same reason. An
Independent PR Review never shows its key. The owner chose this in round 1
of PR #1014.

PR Review has steps of its own, in `PrReview::Guided`
(`pr_review/guided.md`). `.steps_for_section` returns them for a PR Review
section before it looks at files, since a PR Review section has two.
`.steps_for` has no PR Review case: Code Review's generation guidance
sends a PR Review prompt to `PrReview::Guided.guidance` before it reads
the file range.

## Measuring a format before it is offered

`.steps_built_types` and `.steps_built?(plan)` say which types have
Guided steps built, offered or not, for `script/guided_steps_measure.rb`
(slice E). Every standing type has them; Bug Hunt, the one type with
none, is never a standing type, which `guided_spec` holds. They differ
from `.guided_format?`, which says what the product offers.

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

## Offered since slice D

Slice B built the mode behind `.guided_offered?`, which answered false.
Slice D removed it, so `.guided_format?` decides alone and a junior on
Automatic gets a Guided review by the shared rule. The learner's standing
choice is Setup's "Support for Code Review" select, stored in
`users.section_kind_support_modes`; Add stays type-only. A Guided section
whose judge fails is dropped (`CodeReview.ships_unjudged?`).

## Where Code Review routes for itself

`GuidedSteps::Kind#judge_task_for` and `#judge_guidance_for` don't call
`super`, so `CodeReview` routes each case itself: a Guided section to the
shared guided task and `#guided_judge_guidance` for its config, after
`MultiFile::JUDGE_GUIDANCE` when it has files; an Independent section with
files to `MultiFile`; and everything else
through `super` to `BugHunt::KindHooks`. `CodeReview.demand_supported?`
answers false for a Guided section, since demand observations describe
normal-demand work. Mastery, rung, level suggestions, recall and targeted
sections already leave out a Guided section through the shared
`mastery_evidence?` and `SectionDemand` rules, so they needed no change.

`.guided_grading_line` appends `GuidedSteps::Kind#guided_grading_sentence`,
for the section's config, to Code Review's single-file or multi-file grading
note for a Guided section only.
