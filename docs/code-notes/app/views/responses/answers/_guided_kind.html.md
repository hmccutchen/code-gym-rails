# app/views/responses/answers/_guided_kind.html.erb

The answer partial of a kind that extends `ExerciseSection::GuidedSteps::Kind`
and has nothing of its own to add, Pattern and Architecture today
(`GuidedSteps::Kind#answer_partial`). System Design keeps its own wrapper
for its reference design.

It reads the steps with `GuidedSteps.read`. With no steps it renders
`_textarea` itself, with `-%>` trimming the line end, rather than going
through `_guided_steps`' own fallback. That fallback sits inside an
indented branch and adds indentation and blank lines, and the page
snapshots in `existing_account_pages_spec` hold an Independent section's
page to the byte. With steps it renders the shared `_guided_steps`.
Once the section is reviewed it shows each keyed option as "the sample
answer's" choice with its reason, when the kind's `.samples_shown?` agrees
for this section and its stored review. Every kind says yes by default
(`GuidedSteps::Kind`); Code Review says no for a Guided PR Review whose
review carries no grade (`CodeReview::Guided`), so the partial asks the
kind and never names one. A written-only kind has no keyed option, so the
block never appears for it.
