# app/models/exercise_section/code_review/pr_review/guided.rb

`PrReview::Guided` holds a Guided PR Review's steps, built dormant in
CG-03.4 slice E. `CodeReview.guided_format?` still makes every PR Review
section Independent, and the automatic limit keeps PR Review off a Guided
day's roll, until the paid measurement (E2) and the offer (E3). The owner's
decisions of 2026-12-16 are in
[Guided Code Review](../../../../../../decisions/system-design-and-debugging.md#slice-e-multi-file-and-pr-review-2026-12-16).

## The steps

`STEPS` is Code Review's `STEPS` with its own `STEP_ORDER`, fit basis and
miss basis, so the shape, the lengths, the reveal after step 1 and the
boundary's step checks are the same as every other Code Review format.

- Step 1 is written: whether anything blocks merging and, if so, where.
  About half of PR Reviews have nothing blocking, so its rule says it reads
  the same whether or not anything blocks merging, and never points at a
  file, line or construct.
- Step 2 is a choice about what goes wrong against the requirements, if
  anything.
- Step 3 is a choice about what the review should ask for.

Steps 2 and 3 carry the same rule for their prompts, worded once as
`NEUTRAL`. The blind judge never sees those prompts (the owner's decision),
so the generation prompt is the only place the rule can be stated; without
it a step 2 such as "What goes wrong when an empty list reaches
`available?`" would tell the learner there is a problem and where. The
owner chose this over showing the judge the choice steps (round 1 of
PR #1014).

## The two fixed phrases

`FIXED_OPTIONS` maps each choice step to the one phrase that says nothing
blocks merging: "Nothing: it meets every requirement" for step 2 and
"Approve: nothing blocks merging" for step 3. Fixed wording lets ingest
check the steps against the PR's real verdict. Each step offers its phrase
exactly once on every Guided PR Review, as the best option exactly when the
target case is acceptable. `.guidance` tells the provider where the phrases
go for this target, and `.steps_mismatch` checks it at ingest, comparing
each option word for word after trimming whitespace. A mismatch is refused
as `pr_review_steps_mismatch` (`CodeReview::Checks`), with its own retry
line. The step numbers in every message come from `.step_number`.
Every message reads the same whichever case was requested: a refusal is
logged before review, and a message that said where the phrase belonged
would write the section's private case into the log.

## Generation

`.guidance` follows PR Review's own guidance with the shared Guided lines
for `STEPS`, then `STEPS_LINE`, then the fixed-phrase line. `STEPS_LINE`
replaces Code Review's own, which names `issue`, `why_it_matters` and `fix`,
fields a PR Review key doesn't have; it names `PrReview::KEY_FIELDS`
instead. There is no line about the prose pointing at the issue: PR
Review's guidance already says the question, scenario and requirements
must not hint at a defect or a verdict. `.schema_fields` puts the steps and
synthesis in the schema before the key.

## Where the steps are read

- `PrReview.valid_context?` accepts `parts` and `synthesis` on a Guided
  section, at ingest and in `Grading.gradable?`, which reads whether the
  section is Guided before it drops the server stamps.
- `Grading.public_context` gives the grader the learner's answers in words
  (`GuidedSteps.in_words`, which shows no key) and the self-rating.
- `PrReviewPrompt` adds one grading line, and shows the blind judge step 1's
  prompt and the synthesis prompt only (`pr_review_prompt.md`).
