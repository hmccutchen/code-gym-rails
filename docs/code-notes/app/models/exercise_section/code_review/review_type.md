# `ExerciseSection::CodeReview::ReviewType`

One Code Review type a learner can choose: application code, test file,
schema review or multi-file. `CodeReview` holds one instance per type
(`APPLICATION_CODE`, `TEST_FILE`, `SCHEMA_REVIEW`, `MULTI_FILE`) and lists
them, with `PrReview` and `BugHunt`, in `.format_variants`, the one list of
what counts as a Code Review format (`.format_variant?`).
`.addition_variants` is that list and `.standing_variants` is that list
without `BugHunt`, so Add offers every type and Setup offers every type but
Bug Hunt. The owner decided on 2026-12-10 that a learner may pick
the type; see `docs/decisions/code-review-content-modes.md`, "Choosing the
type".

## Shape

A type answers the same questions as the other named variants:

- `key`: the choice token. It is stored in
  `exercise_additions.requested_variant` and `users.section_kind_variants`,
  so it must never change. Keys stay distinct from each other and from
  every `ExerciseSection.keys` entry (`exercise_addition_spec`).
- `eligible_context?(rung:)`: the three single-file types fit every
  language and level. Multi-file fits a level only where
  `CodeReview.file_range(files: :multi, rung:, mode:)` allows more than one file,
  so it is never offered at junior. The check derives from
  `MULTI_FILE_RANGES` and names no level.
- `plan_fields(roll_mode:, source_for:)`: the plan's Code Review format.
  `DailyPlan` passes both callables, so the type never reads the mode
  weights or `RealSource` itself. A single-file type may still be grounded
  in a `RealSource` excerpt, as an automatic day of the same mode may.
  Multi-file rolls its mode from `CODE_REVIEW_MODE_WEIGHTS` and never takes
  an excerpt. Every type sets `variant_resolved: true`, so
  `CodeReview.select_delivery_variant` cannot turn a chosen application
  code review into PR Review at draft time.
- `delivered?(section, plan:)`: whether a judged Add matches the request.
  A single-file type compares the plan's mode with its own. Multi-file has
  no mode of its own, so it accepts any plan mode that can show files and
  is not PR Review (`CodeReview.multi_file_mode?` and
  `.ingest_variant?`). It reads no `DailyPlan` constant, so the type never
  depends on the mode weights. `review_type_spec` holds each type against
  a matching plan, the wrong mode, the wrong files, PR Review and Bug Hunt
  sections, a section of the other shape and a missing plan.

## Why commit checks the plan

A PR Review or Bug Hunt section carries its own marker, so
`delivered?` reads the section. A test-file or schema review section
carries nothing that names its type, and adding a marker would be a new
stored field every reader would have to tolerate. Commit checks the plan
that produced the section instead: `JudgedGeneration` hands it back on
`AiService::JudgedSet#plan`, and the type compares the plan's mode and
files, then checks that the section is neither a PR Review nor a Bug Hunt
and has files only when the type asks for them. A judged set with no plan
fails the check, so an unknown result is never appended.
