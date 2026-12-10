# System Design and Debugging

CG-01 adds two assessed kinds: System Design ("Design from requirements"),
where the learner designs a small system from stated requirements, and
Debugging ("Symptom-first debugging"), where the learner works from a symptom
to its cause through two or three stages of evidence. Each comes in a Guided
and an Independent support mode. The product decisions are the owner's, from
the CG-01 roadmap and the implementation specification of 2026-12-10. This
doc records how the code carries them, one slice at a time.

## Foundation (CG-01.11)

The foundation ships before anything writes a System Design or Debugging
section. Before it, the code failed on an unknown kind: the page could not
render one, `ConceptBucket` had no vocabulary for its bucket, and mastery
reconciliation refused its section key. Registering both kinds while they
are still dormant removes that risk, and it sets the rollback floor: once a
later release writes rows, rolling back below this release breaks reading
those sets.

### Two dormant kinds

`ExerciseSection::SystemDesign` and `ExerciseSection::Debugging` are appended
to `ExerciseSection.all`, never inserted, so every stored layout and every
reader that sorts by registry order keeps its order. Each extends
`ExerciseSection::Dormant`:

- **Not offered.** `.offered?` is false. Every place that lets the learner or
  the planner choose a kind reads `ExerciseSection.offered`, so neither kind
  can be planned, added, chosen in Setup, swapped into the regular pair,
  scheduled for a finding or used as a recall context. Neither is in any
  layout slot. `.recall_context?`, `.finding_host?` and `.finding_artifact?`
  keep their false defaults.
- **Fails loudly when reached.** The hooks that plan, draft, judge or grade
  the kind raise `ExerciseSection::DormantKindError`.
- **Readers tolerate it.** The page renders the section with the shared
  scenario and question and a textarea answer, History and the review
  render it, and mastery, the rung ledger and account deletion read it like
  any other kind. `SectionKindGuide` and the locale have copy for both.

A kind stops being dormant when its class drops the `extend`. System Design
does so in CG-01.12. Debugging's hooks become defined in CG-01.13, while its
`.offered?` stays false through that slice; Debugging becomes offered in
CG-01.14.

### Own buckets

Each kind records under its own language-independent bucket (`system_design`,
`debugging`) with its own vocabulary in `ConceptVocabulary`, shared with no
other list. Bug Hunt keeps its own identity under Code Review; the two
Debugging formats never pool evidence. `ConceptBucket.valid_identity?`
accepts both buckets, so stored mastery rows validate. While the kinds are
dormant, their buckets stay out of `ConceptBucket::LANGUAGE_INDEPENDENT`,
which is derived from the offered kinds, so Learn, Progress, recognition
guides, drills and recall list nothing from them.

The concept lists are a first draft taken from the grading criteria in the
specification (responsibilities, interfaces, state, failure handling,
consistency, growth and migration for System Design; common causes such as a
timing boundary, a duplicated side effect, a cache stampede and lock
contention for Debugging). Nothing reads them while the kinds are dormant,
so they can be revised before CG-01.12 and CG-01.13.

### Support modes

`ExerciseSection::SupportModes` gives each kind a Guided and an Independent
variant (`system_design_guided`, `system_design_independent`,
`debugging_guided`, `debugging_independent`). Keys are unique across every
kind. `addition_variants` and `standing_variants` stay empty for both kinds
until CG-01.12 and CG-01.14 offer them.

A plan names a mode through `support_modes: { kind_key => mode }`.
`ProblemSetIngest` stamps `support_mode` on that kind's section and strips a
provider-written one, since it is one of `SERVER_STAMPS`; the judge strips
it with the other stamps. No plan names a mode yet, so nothing is stamped.
The stamp is named `support_mode` because `practice_adjustment` already has a
`"support"` mode that means something else.

### Normal demand

The specification's evidence table says guided work counts toward exposure,
completion and workload, but not toward `ConceptMastery`, `RungLedger`,
`LevelSuggestion` or finding resolution, and cannot host finding practice.
`SectionDemand` is the one rule: `.reduced?` (eased or guided) and `.normal?`
(a known rung and not reduced). Every reader that tested `eased` now reads it.
Readers that never required a rung stamp read `.reduced?`, so their answer
for older sections without `pitched_at` does not change. A guided section is
also not mastery evidence for either kind (`SupportModes#mastery_evidence?`),
and a guided section that addresses a finding records the adjustment
`guided` with the effect `normal_retry`. Behavior is identical today, since
no section is guided.

### Answers and stages

A Guided answer is canonical JSON behind a `parts:` prefix in the existing
one-string-per-section answer, checked against the section's part and option
ids (`StructuredAnswer`). An all-blank encoding counts as unanswered, through
the existing `DailyResponse.answered?` authority. Only the two new kinds read
the prefix.

`daily_responses.debugging_stages` (jsonb, non-null, `{}`) will hold the
Debugging stage answers frozen before later evidence is shown. This release
ships only the reader (`DebuggingStages`). Account deletion already removes
the whole response row, so the deletion map needs no new entry.

### Shared-code fixes

`DailyPlan::CodeReviewFormat` used to treat any requested variant as a Code
Review format: it asked the variant for `code_review_mode` and replaced the
planned Code Review fields with the variant's. A variant of another kind now
keeps the planned Code Review format (automatic or standing) and merges its
own fields into it, and only a Code Review variant counts as a requested Code
Review type. Every answer carries `support_modes`, empty unless a variant
names one, so the format stays a complete set of fields.

### Deployment

Two reversible migrations ship with the readers, following
`.claude/rules/deployment.md`:

- `AllowSupportVariantsOnExerciseAdditions` widens
  `exercise_additions_requested_variant` so each support variant is accepted
  only with its own kind. Its `down` refuses once a request names one.
- `AddDebuggingStagesToDailyResponses` adds the column. Its `down` refuses
  once a response holds a frozen stage.

Nothing writes either until a later slice, so this release is safe to roll
back until then. Once a later release writes System Design or Debugging
rows, this release is the rollback floor.

This release renders stored System Design and Debugging rows on Today,
the submitted dashboard and History. It does not review a day that holds
one (the grading hooks raise `DormantKindError`), expire a queued Add
request for one (`ExerciseAddition` checks its kind against the offered
kinds on every save), or re-save a stored level or lock for one (Setup
refuses the save while the stored value names the kind). Before rolling
back to this release, run these read-only queries against production. Any
`open_sets`, any queued or running request, or any user counted names
something that will stop working after the rollback. A set is open while
it is unsubmitted or while any of its active sections has no stored review,
since `ResponseReview` keeps a partial review and a retry builds its day
context from every active section, the System Design or Debugging one
included:

```sql
SELECT count(*) AS sets, count(*) FILTER (WHERE r.submitted_at IS NULL OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(COALESCE(e.section_order, to_jsonb(ARRAY(SELECT jsonb_object_keys(e.problem_set))))) AS active(key) WHERE r.ai_review IS NULL OR NOT r.ai_review ? active.key)) AS open_sets FROM daily_exercises e LEFT JOIN daily_responses r ON r.daily_exercise_id = e.id WHERE e.problem_set ?| array['system_design','debugging'];
SELECT status, count(*) FROM exercise_additions WHERE kind IN ('system_design','debugging') GROUP BY status;
SELECT count(*) FROM users WHERE section_kind_levels ?| array['system_design','debugging'] OR locked_section_kinds ?| array['system_design','debugging'];
```
