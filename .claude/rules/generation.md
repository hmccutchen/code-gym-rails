---
paths:
  - "app/models/practice_adjustment.rb"
  - "app/models/{finding_judgment,finding_criterion}.rb"
  - "app/models/immediate_finding_plan.rb"
  - "app/prompts/reference_check_prompt.rb"
  - "spec/prompts/reference_check_prompt_spec.rb"
  - "spec/fixtures/reference_check/**"
  - "app/prompts/immediate_finding_prompt.rb"
  - "spec/**/*{finding_generation,finding_judgment}*"
  - "app/services/practice_generation.rb"
  - "app/services/practice_generation/**"
  - "spec/prompts/practice_guidance_spec.rb"
  - "app/clients/{ai_service,fake_service,caller_zone_thread}.rb"
  - "app/prompts/{generation_prompt,section_judge_prompt,section_context,pseudocode_prompt,duck_prompt,pr_review_prompt,variant_prompts,debugging_prompt}.rb"
  - "app/models/{problem_set_ingest,planted_key}.rb"
  - "app/models/planted_key/**"
  - "app/services/{judged_generation,exercise_draft}.rb"
  - "app/prompts/generation_prompt/**"
  - "app/services/judged_generation/**"
  - "app/models/{exercise_section,concept_vocabulary,language_prompts,scenario_pools,concept_bucket,real_source,judge_verdict,verdict_schema,code_format,daily_exercise,suggested_concept,mermaid_source,bug_hunt_gotchas}.rb"
  - "app/models/exercise_section/**"
  - "app/models/code_format/**"
  - "app/clients/code_format/**"
  - "app/jobs/{generate_daily_exercises_job,regenerate_exercise_job}.rb"
  - "app/views/responses/bodies/**"
  - "script/{compare_models,model_comparison,forced_concept_drafts,solve_agreement,report_answer_positions,answer_position_balance,key_sheet_export,key_sample_drafts,draft_key_samples,bug_hunt_measure}.rb"
  - "spec/fixtures/judge/**"
  - "spec/**/*{ai_service,judged_generation,exercise_draft,section_judge_prompt,section_context,pseudocode_prompt,duck_prompt,problem_set_ingest,exercise_section,real_source,judge_verdict,code_format,concept_vocabulary,generate_daily_exercises,regenerate_exercise}*"
  - "app/models/{daily_plan,section_rotation,day_hosts}.rb"
  - "app/models/exercise_history_entry.rb"
  - "app/views/responses/answers/_design_comparison.html.erb"
  - "app/views/responses/_answered_sections.html.erb"
  - "app/javascript/controllers/comparison_answer_controller.js"
  - "spec/**/exercise_section/**"
  - "spec/**/*{design_comparison,generation_prompt}*"
---

# Generation, judging and section kinds

A training focus can suggest a scenario for ordinary practice. Preserve the
assigned learning objective and use the existing planner and judge. See
[Training focus](../../docs/decisions/training-focus.md).

An explicit finding target requires a validated source and an independent, grounded judgment on a fresh public artifact. The committed target and its acceptance belong in private exercise plan notes. Keep them out of the learner-visible artifact and the versioned practice-schedule envelope. See [Finding-specific practice](../../docs/decisions/finding-specific-practice.md).

A System Design finding criterion quotes one item of the learner-visible
`functional_requirements` or `constraints` list, never the reference
design, and a short finding task asks for both lists through the kind's
`.finding_shape`. See [Findings](../../docs/decisions/system-design-and-debugging.md#findings).
A Debugging finding criterion quotes the public `symptom`; Debugging has no
`.finding_shape`, since its immediate attempt is off (`.immediate_finding?`
is false). See
[Debugging for learners](../../docs/decisions/system-design-and-debugging.md#debugging-findings).

An immediate application uses the source language, the chosen kind's difficulty and a short public task. Use the same independent judge on the final public fields. Store the accepted artifact and its private target on the immediate attempt, outside daily generation and planning.

The initial draft and its schema request only the kind chosen by `DailyPlan`.
A successful commit writes the delivered key in `section_order` with its
content. Read active sections through `DailyExercise#active_section_keys`
for both new manifests and historical sets.
See [Single initial exercise](../../docs/decisions/single-initial-exercise.md).

Enrolled protected-practice generation takes one captured adjustment per
kind through prompt, retry and ingest. Locks suppress easing and gap help;
only simplified reasoning stamps eased. Validate fixed concepts on the
first draft too, prune extras, and strip provider stamps. Kind-owned format
rules remain unchanged. Gap data never enters logs. See
`docs/decisions/protected-practice-opportunities.md`.

Generation captures assessed performance and delivered-content history as
separate inputs and reuses both on retries. Pending answers and draft
ratings reach neither performance nor its diagnostics; delivered concepts
and scenarios are repetition-only context and contain no answer keys
(`docs/decisions/personalization-loop.md`).
Performance and its completion projection exclude supplementary bug hunts;
delivered repetition history keeps them. One captured server `kind_rungs`
map supplies initial/retry rendering, ingest, ladders, the judge, requested
diagnostics and the new plan-notes snapshot. The draft also captures the
profile's baseline level for rendering and diagnostics. Optional prompt
keywords preserve direct callers' defaults.
Existing unstamped rating-driven easing is not reconstructed (#714).

A generated recall question is not part of generation. The daily job only
queues `PrepareDailyRecallJob` after a saved scheduled set, never a
click-started one, and
`daily_recall_isolation_spec` holds it to that. See
[Daily recall](../../docs/decisions/daily-recall.md#generated-questions).

Each entry states what a change must not break. An entry that names a
`docs/decisions/` doc has its full reasoning, measurements and history there;
read it before changing that area.

- **Two-stage generation** (`docs/decisions/two-stage-generation.md`): Every
  generation, weekends and regeneration included, drafts a set, then
  `JudgedGeneration` judges each section: keep, edit prose (`.prose_fields`
  only, never code or the planted defect) or reject. There is no single-stage
  path (#703); a script that wants a draft alone calls `ExerciseDraft.call`.
  `RegenerateExerciseJob` runs under a `GenerationDeadline` measured from its
  claim (`DailyExercise::REGENERATION_DEADLINE`; the claim window adds
  `WRITE_MARGIN` for the write after the last call): `#call_and_log` starts
  no call unless its worst case ends in time, a retry also reserves its
  re-judge, a late retry or a retry whose re-judge the deadline stops drops
  only its section, and kept sections land.
  `JudgeVerdict.parse` is the boundary, and evidence is deliberately not
  matched against the section text. A rejection buys
  `DailyPlan::Result#judge_retries` retries (two for a daily kind, one
  otherwise) with the concept fixed, then a drop recorded in
  `dropped_sections`; a retry whose section fails `.reject_unusable!`
  (`UnusableSectionError`) spends one retry and the loop goes on, while any
  other retry failure, a wrong concept or a missing section included, drops
  at once; a retry's prompt names the recorded cause (the judge's principle
  or the refusal code, with the failed check when the refusal names one, as
  PR Review's key and context checks do) through one fixed line in
  `GenerationPrompt::RetryReasons`, or no reason when none is recorded, and
  never the draft or the judge's own words; a judge failure keeps the draft,
  except where the kind's `.ships_unjudged?` says no (a `bug_hunt` section,
  a `code_review` with files, or a Guided `code_review`, is dropped). When the only planned section
  is dropped, `AllSectionsRejectedError`
  leaves generation eligible for the existing retry flow. Failed generation
  earns no scheduling service or workload credit. The judge sees one section
  with no concept history, answer keys, `SERVER_STAMPS` or the kind's
  `.judge_hidden_fields`, plus the kind's `.judge_attachment` (a multi-file
  code review's files, every line numbered).
- **Coding Challenge** ([behavior checks](../../docs/decisions/two-stage-generation.md#coding-challenge-behavior-checks-cg-061)):
  Keep observable requirements and material edge cases in the kind's generation
  and ordinary judge guidance. Preserve equivalent solutions and keep demand
  observations descriptive.
- **Architecture options are all viable**
  ([Architecture decision quality](../../docs/decisions/architecture-decision-quality.md)):
  no offered option breaks a limit or guarantee the scenario says must
  hold; every other stated fact (today's latency, team size, budget) is
  weighed as the tradeoff. Generation asks for it and the judge rejects a
  breach as `reasoning_failure`, in both modes, and never rejects an option
  for doing badly on a fact that sets no limit; both lines read
  `Architecture::MUST_HOLD`, and the judge keeps or rejects, never edits
  options.
- **JSONB problem sets**: `problem_set` column stores `{ code_review: {...}, pattern: {...}, challenge: {...} }`. Accessed via convenience methods on `DailyExercise`.
- **Closed concept vocabulary**: each section is tagged with one concept from a fixed per-language list (`ConceptVocabulary::RAILS_CONCEPTS` / `JS_CONCEPTS`), narrowed further at generation time for a schema-review `code_review` day (see below); anything a provider invents is normalized to `"other"` so concept history stays aggregatable.
- **Kind difficulty expectations**
  (`docs/decisions/kind-difficulty-expectations.md`): every kind supplies
  `difficulty_definition(rung:, mode:, section:)`, composing the shared
  standard with its own `RUNG_GUIDANCE`. Generation passes mode; the section
  judge, grading and walkthroughs pass the stored section (PR Review's own
  judge and grader name only the level). The same value
  supplies the effective reference rung; ladders retain kind ownership
  until the renderer groups compatible guidance. Baselines remain with ladders,
  which cannot override them or the format. Reuse comparison guidance
  and bug-hunt `RUNG_LINES`/`RUNG_FOR`, including principal as senior;
  never dispatch by kind or mode in shared prompts. Preserve format
  counts, hidden keys, actual-problem grading and historical evidence.
- **`code_review` content modes**
  (`docs/decisions/code-review-content-modes.md`): every automatic day's `code_review`, weekends included, rolls
  `application_code`, `test_file` or `schema_review`
  (`DailyPlan::CODE_REVIEW_MODE_WEIGHTS`) unless the learner chose a type
  in Add or Setup (`CodeReview::ReviewType`, "Choosing the type" in the
  same doc), and `bug_hunt` comes only from an explicit Add; only `schema_review` narrows to
  `DATA_MODELING_CONCEPTS` via `ConceptVocabulary.selectable_for_section`. A
  Ruby `application_code` or `schema_review` day may be grounded in a
  `RealSource` excerpt; `test_file` has no pool. Ingest stamps the server's
  own `scenario` and `source`, plus `current_schema` for a migration excerpt,
  and `RealSource` entries are appended, never inserted. A multi-file day
  (`docs/decisions/multi-file-code-review.md`)
  shows 2 or 3 files (`file_N_path`, `file_N_code`, `file_N_changed` quotes,
  resolved into the server's `file_N_changed_lines`) in
  place of the snippet and diagram, in a range `CodeReview.file_range` sets
  from `DailyPlan::Result#code_review_files` and the rung, and a range of one
  keeps today's prompt byte for byte. `GenerationPrompt` passes the range to
  every kind as `file_range:`, and `ExerciseDraft` hands the same range to
  ingest, whose `.reject_unusable!` refuses a section outside it. Live at
  `multi: 0.25` with guards: the key adds `files` and `evidence`, and one
  that fails (`files_unmatched`, `evidence_unlocated`) is dropped with the
  section kept until keyed grading; the judge gets `MultiFile::JUDGE_GUIDANCE`
  and the grader `MultiFile::GRADING_NOTE`, which reads no key. Files never
  roll on a `bug_hunt` day, and a section with files is dropped when its judge
  fails (`.ships_unjudged?`), as a bug hunt is. Authentic PR Review is
  always two files (`PrReview::FILE_RANGE`, through `CodeReview.file_range`'s
  `mode:`), Ruby only, at every level since the owner's decision of
  2026-12-10; generation's depth comes from `PrReview::RUNG_GUIDANCE`, and
  the judge and grading get only the level's name (open in #851). On the
  day a Code Review finding is planted, the automatic roll or a standing
  type gives way to one application code file with no excerpt, so no PR
  Review is rolled for it (revised 2026-12-21;
  `docs/decisions/multi-file-code-review.md`, "Every level"). A PR Review
  judge's keep agrees with the key on the case alone when acceptable, and
  for a flawed case also on the requirement number and one evidence line,
  never the results' wording; only the key is held to the case rule on its
  results (`PrReview::Judgment.matches_key?`, `PrReview.key_failure`;
  `docs/decisions/system-design-and-debugging.md`, "PR Review judge's own
  results (2026-12-17)").
- **`bug_hunt`, the fourth `code_review` mode**
  (`docs/decisions/bug-hunt.md`): A goal line (`purpose`, at most
  160 characters, deleted on every other mode, so it marks the section) and
  at most `BugHunt::MAX_LINES` shown lines of core Ruby or ES-module
  JavaScript with one trap from `BugHuntGotchas`, picked never-seen-first
  into `plan_notes["bug_hunt"]`, never the section, and never the week's
  featured concept (`BugHuntGotchas.pick(featured_concept:)`). Only when a
  learner names it in Add, on any day; no roll lands it, since the weekend
  rule was retired (2026-12-09); single-file, never `RealSource`; its
  vocabulary is the picked entry's concept, and every other kind's
  vocabulary that day leaves that concept out. No output: ingest refuses a
  result comment. The key adds an optional code `witness`
  (async witnesses return a snapshot), `looks_right_on` and
  `fixed_snippet`; the quote check reads `issue` only. `purpose` is never a
  prose field. Registry entries are appended, never inserted, and avoid
  traps a formatter rewrites. What needs a re-measure is listed once, at
  the end of the decision doc's measurement section; the run steps are in
  `docs/code-notes/script/bug_hunt_measure.md`.
- **Design comparison**
  (`docs/decisions/design-comparison-the-second-fixed-section.md`):
  `ExerciseSection::DesignComparison` is one of the default preferred kinds.
  The exercise offers two working pieces that differ on one principle.
  The engineer picks one and names the deciding fact.
  The server rolls A/B order in `.arrange!`. `answer_key` never reaches the
  page, the judge, the duck (which gains only `piece_a` and `piece_b`) or the
  `[difficulty_diagnostics]` log before review, and the judge's outcomes for
  this kind omit evidence and reason, with the reply parsed `log_raw: false`.
  Each blind solve is a `JudgedGeneration::Solve`, handed back on
  `AiService::JudgedSet#solves` and written to `judge_solves` by
  `PracticeGeneration::Shared#record_judge_solves` (used by the set commit and
  the append), in the set's transaction; solves never ride
  `outcomes` or `finish`, and `shipped` comes from the control flow.
  `.reject_unusable!` refuses unusable pieces or keys; `DEFERRED_CONCEPTS`
  stay out of its vocabulary; `.rejudge_edits?` is true only here;
  `REJECT_SOLVE_MISMATCH_BELOW_PRINCIPAL` stays false until a person has read
  the disagreements; its reference stays closed until opened.
- **Scenario flavor** (`docs/decisions/scenario-flavor.md`): Each day's
  scenario setting comes from one prompt line offering a pool from
  `ScenarioPools::ALL`, rolled once a day by `DailyPlan`
  (`SCENARIO_FLAVOR_WEIGHTS`). Flavor is setting only: concepts come from each
  section's vocabulary, and solving must never need domain or company-internal
  knowledge. `ambiguity_hunt` keeps its own scenario, and a `RealSource`
  `code_review` describes Code Gym.
- **Meta-skill concepts** (`docs/decisions/meta-skill-concepts.md`):
  `ConceptVocabulary::META_SKILL_CONCEPTS` are reasoning skills listed in both
  language vocabularies, hosted only by `code_review` (non-schema modes),
  `pattern` and `challenge`; `parsons_problem` excludes them explicitly.
  `GenerationPrompt::ConceptGuidance#meta_skill_framing_guidance` requires
  such a section to still hold one findable issue, and
  `AiService#annotate_retention_concept` names hosts through `DayHosts`,
  which reads `ConceptVocabulary.selectable_for_section`.
- **Parsons block count** (`docs/decisions/one-answered-authority.md`):
  ingest refuses a new Parsons draft without 5 to 8 usable blocks
  (`ParsonsProblem::BLOCK_COUNT`; `blocks_missing`, `blocks_count`). Stored
  shorter sets still render, submit and grade, because no reader calls the check.
- **The fourth slot** (`docs/decisions/the-fourth-slot.md`): An optional
  fourth key (`plan_review`, `ambiguity_hunt`, `pseudocode_to_code`) with its
  own language-independent vocabularies and buckets, planned on a separate
  track holding one concept (`FOURTH_SLOT_CAPACITY`): reinforcement is cut to
  one and gives the slot up to an overdue retention check. The
  `planted_ambiguities` answer key must never reach the page, a pre-submission
  AI context or logs; strip sites go through
  `ExerciseSection.without_answer_keys` or, for one section,
  `.section_without_answer_keys`. `AmbiguityHunt.reject_unusable!`
  refuses only when that kind won the slot, a refusal costs only that section,
  and a wrong planted count is not a failure.
- **System Design and Debugging**
  (`docs/decisions/system-design-and-debugging.md`): `system_design` and
  `debugging` are appended to `ExerciseSection.all`, each with its own
  language-independent bucket and vocabulary. `system_design` is offered
  since CG-01.12, appended to `thirds`; `debugging` is
  offered since CG-01.14, appended to `fourths`. A System Design
  section's mode reaches generation and the boundary as `support_mode:`;
  ingest refuses steps on an Independent section, and a Guided section's
  keyed options move into `answer_key` in `.arrange!`. A junior (or
  rung-less, as the plan is) vocabulary leaves out
  `SystemDesign::JUNIOR_EXCLUDED_CONCEPTS` through `.narrow_vocabulary`. Choosing reads
  `ExerciseSection.offered`; reading reads `.all`, so a stored section of
  either renders and records. Debugging's whole case is generated at once, with later stages and
  the key under `answer_key`; its own judge (`Debugging::Judgment`,
  `DebuggingPrompt`) keeps or rejects, never edits, and a judge failure
  drops it. A Guided Debugging case has fixed sub-prompts per stage
  role and one hint per stage (at most 240 characters, never the cause):
  the stage 1 hint is public, later hints sit in `answer_key.stages[n].hint`
  and `Debugging.visible` reveals each with its stage. A Guided case missing
  a hint is refused as `stages_unusable`, and an Independent case has hints
  stripped. `.arrange!`, the schema and `reject_unusable!` take
  `support_mode:`, and Debugging sets no `default_scaffold`. A rejection's
  retry names its defect's own `RetryReasons` line (`JudgeVerdict#retry_cause`,
  `debugging.<defect>`); outcomes and logs keep the principle, and the
  `stages_unusable`, `stage_one_leaks_cause` and `evidence_out_of_order`
  lines name the hint. `FakeService`'s set always
  holds a Debugging case. A section with a finding target runs the
  Debugging judge, then the finding judge, and both must keep it; the
  finding judge reads the kind's `finding_judge_note` and the criterion
  quotes the public `symptom`. See
  [Debugging for learners](../../docs/decisions/system-design-and-debugging.md#debugging-for-learners-cg-0114).
  A plan names a Guided or Independent mode
  in `support_modes` (decided by `DailyPlan::SupportMode`); ingest stamps `support_mode` from it, a server stamp
  stripped from provider output and from the judge. Guided steps are
  `GuidedSteps`, which any kind can extend; CG-03.3 adds them to more kinds
  ([Guided steps for more kinds](../../docs/decisions/system-design-and-debugging.md#guided-steps-for-more-kinds-cg-033)).
  Pattern (keyed choices) and Architecture (written steps only) have them
  since slice B, offered in Add and Setup since slice D with Guided at
  junior by the shared rule; single-file Code Review has them since CG-03.4
  slice B, offered since slice D (chosen in Setup only, Guided at junior by
  the same rule), with the step keys under `answer_key.parts` beside
  its planted key, in a fixed step order (`Config#step_order`) from which
  its prompt lines, schema example, order check, judge line and retry line
  are built; every guided line is added only for a
  Guided mode or section, so Independent prompts stay byte for byte.
  Multi-file and PR Review have Guided steps of their own since slice E,
  offered since E3 (2026-12-19), when `.guided_format?` began saying yes to
  every type but Bug Hunt and an automatic Guided day began rolling its
  type as an Independent day does: a Guided PR Review's steps 2
  and 3 each offer one fixed "nothing blocks merging" phrase, the best
  option exactly when the case is acceptable, which ingest checks
  (`pr_review_steps_mismatch`, whose message names no case), every step
  prompt reads the same for either case, and its blind judge sees step 1's
  prompt and the synthesis prompt, never the options (`PrReview::Guided`).
  After review its keyed options show only when the review carries a
  grade (`GuidedSteps::Kind#samples_shown?`).
  A Guided Code Review prompt also asks that the prose and step 1 never
  point at the issue (`CodeReview::Guided`), and its steps 2 and 3 are held
  back until step 1 has an answer: the page renders them hidden while
  step 1 has no saved answer and the steps controller shows them once
  step 1 has text, and the duck reads only the saved answer
  (`GuidedSteps::Config#reveal_after_first`, which only Code Review sets,
  read through `GuidedSteps.reveal`). The hold paces the learner and is not
  an isolation boundary: the steps are in the page's HTML, and the judge
  and grading read every step.
  A Guided prompt asks for `Config#short_text_target`, below the
  `short_text_length` the boundary and the retry line name. System
  Design's prompt, in both modes, asks for the same target on each
  requirement and constraint, for `Generation::REFERENCE_DESIGN_TARGET`
  (80% of `PlantedKey::MAX_LENGTH`) on `reference_design`, and for an exact
  constraint count from `CONSTRAINT_COUNT`; its refusal messages name the
  measured cause.
  PR Review's generation, judge and grading prompts ask for
  `PrReview.prose_target` (80%) of each prose limit their checks hold,
  while the checks and retry lines keep the limit and a copied quote or
  path keeps its real one.
  A Guided section's judge guidance ends with `GuidedSteps::Kind#guided_edit_line`
  (System Design keeps its own). A Guided Architecture section's
  `reference` is held until submission: `Architecture.visible` and
  `.judge_visible` both drop it (`.reference_held_until_submitted?`), the
  body partial reads it through `kind.visible` before submission, and it
  stays out of `answer_key`. `.visible` covers the page, the duck and the
  judge; recall is the exception, capturing sections through
  `.section_without_answer_keys` and relying on `SectionContext` printing
  no `reference`, since moving it onto `visible_section` would also change
  Debugging's recall input. Through the same capture, recall's prompt also
  reads a Guided Code Review's held steps; it reads the section only to
  stay away from it and runs before any answer exists (owner, 2026-12-16).
  `.reference_opens_before_answer?` requires the section for every kind.
  `SectionDemand` is the
  one rule for normal-demand work (not eased, not guided, and with
  `.normal?` a known `pitched_at`); no reader tests `eased` itself.
- **Sections are named by kind, never by position**
  (`docs/decisions/kind-named-prompt-sections.md`): every prompt refers to a
  section by its JSON key (`The "architecture" section is…`, the
  fourth-track lines name `@plan.fourth`), since per-user daily kinds make
  the order vary. The fourth-track lines render only when the fourth kind is
  requested, so a retry never names an absent key, and a line comparing
  with another section (`code_review`, `pattern`) renders only when
  `alongside:` (the kinds requested together, so a retry passes none) holds
  it; `generation_prompt_pair_coverage_spec` renders every
  reachable pair to hold both.
  `generation_prompt_section_names_spec` fails on "third section" and the
  like in any prompt snapshot or any Ruby file under `app/` or `lib/`.
- **Which sections count** (`docs/decisions/which-sections-count.md`):
  `DailyExercise#active_section_keys` reads the manifest when present and
  otherwise uses `ExerciseSection.resolved_keys` with the row's own daily
  kinds. It is the single authority for which sections a
  day has; every denominator, the answered count, the submit gate, param
  slices, the duck guard and the review fan-out derive from it. Never count
  `problem_set.keys` or `answers.keys`. `dropped_sections` records why a
  judged day is short.
- **Each section records the rung it was pitched at**
  (`docs/decisions/each-section-records-the-rung-it-was-pitched-at.md`):
  `ProblemSetIngest` strips provider copies, then stamps `pitched_at` (from
  `KindDifficulty#rung_for`) on every returned section, and `eased: true` on
  an unlocked section offered at reduced tier. Both are server-owned, and
  evidence readers ask `SectionDemand`, never `eased` directly. `eased`
  reaches no prompt; `pitched_at` reaches only the review prompt, and the
  judge strips every `ProblemSetIngest::SERVER_STAMPS` field.
- **A new daily set may read open learner reminders**
  (`.claude/rules/learner-notes.md`, `docs/decisions/learner-notes.md`).
  `ReminderOffer` decides which from the finished plan, the prompt lists them,
  and `reminders_used` is a server stamp checked at ingest and again on the
  delivered section. With nothing offered the prompt and schema are unchanged.
- **Exercise code is re-indented once, at ingest**
  (`docs/decisions/exercise-code-is-re-indented-once-at-ingest.md`):
  `ProblemSetIngest#format_code!` runs each kind's `.code_fields` through
  `CodeFormat.all` once, before the boundary checks, so bounds and every
  reader see the shown layout, such as the `code_review` snippet's cap
  (`CodeReview::MAX_SNIPPET_LINES`, which is `RealSource::MAX_LINES` and
  which `SecurityReview` shares): a longer snippet is refused, never cut,
  and design comparison's piece bound counts lines the same way
  (`ExerciseSection.shown_lines`). Ruby uses whitespace-only RuboCop
  `Layout` cops so a planted defect survives; JavaScript uses Prettier. Unparseable code or a formatter that cannot run
  comes back unchanged, and Parsons blocks are never formatted.
- **A hint is bounded** (`ExerciseSection::MAX_TEACHING_NOTE_LENGTH`, via
  `.usable_teaching_note?`): ingest drops a `teaching_note` that is past it or
  not text, and `JudgeVerdict` discards a rewritten one past it and keeps the
  rest of the edit. Reasoning in `docs/code-notes/app/models/exercise_section.md`.
- **Stored answer keys** (`docs/decisions/stored-answer-keys.md`):
  `code_review`, `security_review`, `plan_review` and `pseudocode_to_code`
  plant a key under `answer_key` (`.planted_key?`), each in its own shape,
  quoting code or plan text in backticks. A keyed kind extends
  `PlantedKey::Kind`. `ProblemSetIngest#clean_planted_keys!`, its own step
  after the unusable check, stores every keyed section's key cleaned (a slot's loser
  too, since a judged day can ship it) or deletes an unusable one and keeps
  the section. Keep keys out of the page, blind judgment and assistance.
  Plan Review allows the separate CG-06.2 check below. `ProblemSetIngest` notes
  every keyed section that won its slot, last, as `ok`, `missing`, `too_long` (a field past
  `PlantedKey::MAX_LENGTH`, which drops the whole key, never cuts it), a reason the kind's
  `.unusable_key_reason` names (dropping the key too), or `quote_missing` (a
  backticked span that is neither in the shown code or plan, nor a Ruby
  reference to it, nor in the scenario; the key stays), and
  `GenerationDiagnostics` logs one `[planted_key]` line per note, with its
  attempt, the day's `code_review_mode` and `code_review_files`, the quote tally's counts and no key
  text. The quote match ignores all whitespace. Each backticked span is
  `verbatim` in the code, a Ruby `reference` to it (`KeyReference`), a
  `scenario` match, or `unresolved`, and only an unresolved span makes
  `quote_missing`. Every keyed kind's hidden-key prompt line comes from
  `PlantedKey.hidden_key_line`, ending in `PlantedKey::GROUNDING`.
  Strip sites go through `ExerciseSection.without_answer_keys` or
  `.section_without_answer_keys`, which read `.all_answer_key_fields`; it
  stays at two entries. A reader of a stored planted key goes through
  `PlantedKey.read`, which leaves a Guided section's `parts` out, or
  `.read!`, which also fails loudly on a missing key (PR Review's grading
  and its prompt). Only the ingest cleaning step, each kind's
  `.normalize_planted_key`, reads the raw key, since it runs before the
  steps are arranged; `planted_key_readers_spec` fails on any other raw
  read of `PlantedKey::FIELD`.

Each kind owns its demand-support capability, which defaults to false.
Ordinary single-snippet Code Review, including source-backed application code,
can carry an optional delivered-demand observation from its existing judge. Bind it to the final public task, requested
rung and versioned definition. Omit edited or unsupported evidence and preserve
ordinary verdict behavior. See [Delivered demand observations](../../docs/decisions/delivered-demand-observations.md).

Demand observations support captured single-snippet application, test-file and schema-review modes. New version 2 observations require the private mode capture; legacy application version 1 remains readable. See [Delivered demand observations](../../docs/decisions/delivered-demand-observations.md).

Ordinary Plan Review can carry descriptive version 2 demand observations. Keep
captured modes and public citation fields on the section-kind registry, exclude
planted answer keys, and retain the finding/immediate exclusions. See delivered-demand-observations.md.

Ordinary Coding Challenge supports descriptive version 2 demand observations
from its existing judge, using a nonblank public question and optional starter.
Keep captured mode and citation fields on the kind and preserve all existing
verification, finding/immediate and fallback exclusions. See delivered-demand-observations.md.

Ordinary Design Comparison supports captured version 2 demand observations on
arranged public A/B tasks. Capture only unchanged keeps with an agreeing blind
solve. Edit checks, including restored originals, contribute no observations.
Preserve ordinary solve-mismatch acceptance and private solve receipts. See
[Delivered demand observations](../../docs/decisions/delivered-demand-observations.md).

For [CG-06.2](../../docs/decisions/two-stage-generation.md#private-reference-check-cg-062), keep private reference checks separate from blind judges. Only a sensitive, single-attempt Judging request may validate the final System Design or Plan Review reference. Never send its output to generation or assistance.
