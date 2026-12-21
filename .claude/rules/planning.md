---
paths:
  - "app/models/practice*.rb"
  - "app/models/practice_schedule/**"
  - "app/services/practice_generation.rb"
  - "app/services/practice_generation/**"
  - "app/models/exercise_addition.rb"
  - "app/services/exercise_addition_request.rb"
  - "app/jobs/generate_additional_exercise_job.rb"
  - "spec/**/*practice*"
  - "app/models/concept_mastery/**"
  - "app/models/adaptation_history.rb"
  - "spec/models/adaptation_history_spec.rb"
  - "app/models/{daily_plan,section_rotation,competency_gate,day_size,shared_concept,day_hosts,reviewed_section_results,weighted_roll,generation_ladders}.rb"
  - "app/models/competency_gate/**"
  - "app/models/{concept_mastery,kind_preferences,kind_difficulty,concept_drills,concept_hosts,ladder_coverage,exercise_history_entry,user,daily_exercise,concept_exposure_index}.rb"
  - "app/controllers/{concept_drills,accounts,profile,api_keys}_controller.rb"
  - "app/forms/profile_update.rb"
  - "app/controllers/concerns/exercise_mix_ladders.rb"
  - "app/views/api_keys/**"
  - "app/helpers/api_keys_helper.rb"
  - "app/helpers/daily_kinds_helper.rb"
  - "app/javascript/controllers/exercise_mix_controller.js"
  - "spec/**/*{daily_plan,competency_gate,day_size,shared_concept,day_hosts,concept_mastery,kind_preferences,kind_difficulty,concept_drills,accounts,user_spec,exercise_mix,generation_ladders,section_kind_settings}*"
  - "app/controllers/dashboard_controller.rb"
  - "app/views/dashboard/**"
  - "app/jobs/{generate_daily_exercises_job,regenerate_exercise_job}.rb"
  - "app/models/daily_response.rb"
  - "spec/**/competency_gate/**"
  - "spec/**/*{weighted_roll,daily_exercise}*"
  - "app/models/{daily_kinds,daily_kind_swap,section_kind_settings}.rb"
  - "app/models/{unopened_sets,scheduled_generation,missing_set_state}.rb"
  - "app/models/concerns/generation_pause.rb"
  - "app/jobs/enqueue_due_generations_job.rb"
  - "spec/**/*{unopened_set,generation_pause,automatic_pause,key_hold,scheduled_generation}*"
  - "app/models/daily_kind_swap/**"
  - "app/controllers/daily_kinds_controller.rb"
  - "app/views/daily_kinds/**"
  - "app/javascript/controllers/daily_kind_swap_controller.js"
  - "spec/**/*daily_kind*"
---

# Day planning, sizing and mastery

[Daily recall](../../docs/decisions/daily-recall.md) is optional and outside
the engineering exercise slots. Its outcomes feed only future recall
selection. Practice scheduling, generation, assignment and mastery use
their existing evidence and proceed independently of recall.

New sessions start with one selected kind. `DaySize.initial` supplies the
size without replaying the competency gate. `PracticeSchedule::SingleSlot`
chooses a host from eligible kinds using generated-language service and
language-filtered delivered history, outstanding
needs and kind preferences. A hostable need waiting one eligible-kind
rotation can use the older core-practice opportunity age; supplementary
Bug Hunt deliveries do not reset that wait. History covers at least two
rotations, with no new schedule-note fields. Coverage never creates an extra slot.
[Single initial exercise](../../docs/decisions/single-initial-exercise.md)
records the policy and rollout order.

Protected-practice enrollment follows its existing rollout gate.
Inactive accounts use delivered history and keep their existing concept
guidance without writing a schedule note. Enrolled accounts keep durable
format-3 continuation for kind and assignment service by generated language,
with strict format-1 and format-2 readers available for historical rows
([Protected practice opportunities](../../docs/decisions/protected-practice-opportunities.md)).
Capture under the user lock and validate again at commit.

The default-on mastery writer and all compatible drill commands follow
`docs/decisions/daily-mastery-reconciliation.md`. Receipt/suffix enrollment
is checked fresh under the user lock. Active plus restorable accepted drill
intent counts toward the existing cap; planning reads materialized drill
columns only. Preserve the legacy prefix and first-core countdown guards.
Mastery eligibility must imply adaptation eligibility across registered
kinds and supported modes, so a response's own tick precedes its mastery.
A future mastery-only kind needs an explicit ordering decision.

Each entry states what a change must not break. An entry that names a
`docs/decisions/` doc has its full reasoning, measurements and history there;
read it before changing that area.

- **Track and exercise mix** (`docs/decisions/tracks.md`): Track sets baseline
  difficulty. Track changes preserve weights and exclusions. Keep kind
  selection, per-kind difficulty and future overall graduation separate.
  The historical workload rule in #715 gives no graduation threshold.
  #714 owns protected practice and variety. #718 owns kind-specific
  difficulty definitions.
- **Section kind preferences**
  (`docs/decisions/section-kind-weight-preferences.md`): Exclusions filter the
  optional pool. Optional weights settle otherwise equal optional hosts.
  The stored regular pair supplies a separate tie preference and uses
  the default weight.
- **Pattern** (`docs/decisions/daily-kinds.md`): When Pattern is optional,
  Setup offers How often and Skip. The same controls apply to every other
  eligible optional kind. Regular kinds keep their stored
  optional preferences while the controls are hidden.
- **Setup groups optional kinds by capability family**
  (`docs/decisions/capability-families.md`): "Your regular sections" stays on
  top and the other kinds sit under their family's legend. The grouping is
  display only and planning never reads it.
- **Difficulty targets and locks**
  (`docs/decisions/difficulty-targets-and-locks.md`): Per-kind level targets
  (`KindDifficulty::LEVELS`) and locks; an unset kind follows `skill_level`
  through `KindDifficulty#rung_for`. Manual track changes preserve every
  explicit target and lock, even a target equal to the old or new baseline.
  A lock suppresses `(reduced)` easing and
  both rating adjustments, first exposure included. Targets and locks change
  prompt text only: `DailyPlan`, `ConceptMastery` and `User#concepts_*` never
  read `KindDifficulty`. `DailyPlan` rolls `code_review_files`
  (`CODE_REVIEW_FILE_WEIGHTS`, `:single` on a `RealSource` or `bug_hunt` day) without
  reading `KindDifficulty`; `CodeReview.file_range` turns it into a count
  with the rung later. Weights and difficulty share
  `section_kind_preferences_version`. `POST /learn/prepare_ladders` writes
  only the ladder into each of the user's own `ConceptReference` rows that
  has its reference text, a full reference only where there is none. Generation reads only the user's own ladders
  (`GenerationLadders.for(user, ...)`). `AiService::MAX_LADDER_GUIDANCE_CHARS`
  bounds the ladder block.
- **`bug_hunt` days** (`docs/decisions/bug-hunt.md`): only an explicit
  Bug Hunt Add plans one, on any day. Every automatic day, weekends
  included, rolls `CODE_REVIEW_MODE_WEIGHTS`, which holds none; the
  weekend-only rule was retired on the owner's decision of 2026-12-09, and
  a stored bug hunt is still known by its `purpose` marker, never its date.
  `CODE_REVIEW_MODES` lists every mode, `bug_hunt` included, for readers
  asking what any section could hold. A `bug_hunt` day is single-file without rolling. `code_review` is not a
  planning host on it (`ExerciseSection.planning_host?`, read through
  `DayHosts`; main-track capacity counts planning hosts only), so no
  reinforcement entry, retention check, coverage check or shared concept
  is planned onto a section that moves no mastery. The picked trap's
  concept is left out of every other kind's vocabulary, which `DayHosts`
  reads, so nothing on that concept is planned onto another section either.
  The week's featured concept is left out of the kinds that hide their concept
  in the same way (`featured_concept:`), and the fourth track asks `DayHosts` too, so a
  featured `plan_review`, `ambiguity_hunt` or `debugging` concept waits until
  the week turns over (`docs/decisions/the-weekly-featured-concept.md`).
  `DailyPlan` still reads no `KindDifficulty`.
- **Drills** (`docs/decisions/drills.md`): A drill (`ConceptDrills`)
  moves a concept to the front of `User#concepts_needing_reinforcement`
  and makes it a learning need for eligible hosts. It clears on the same
  co-favourable rating that sets mastery to standard.
  `ConceptDrills::MAX_CONCURRENT` caps drills, a group counting as one, with
  `#can_start?`/`#can_start_group?` as the one statement of it. Drills, like
  every reinforcement entry, are offered only where `DayHosts` says today can
  tag them (`concepts_needing_reinforcement(hostable:)`).
- **Daily kinds** (`docs/decisions/daily-kinds.md`): `DailyKinds.pair`
  normalizes the stored regular pair (empty means `DailyKinds::DEFAULT`).
  `DailyKinds.recorded` resolves a historical row from its plan notes.
  Slot readers use `ExerciseSection.layout(daily:)` or
  `.optional_slots(daily:)`. A new set's active kind comes from its
  manifest. `DailyKindSwap` (`PATCH /daily_kinds/:place`) changes a pair
  place under the user-row lock and writes a `DailyKindSwapEvent`. It
  refuses stale versions and repeats. Since 2026-12-10, when the rules
  against these were retired, a pair may hold more than one fourth kind,
  Add may add a second fourth, and Skip may cover a whole group. A regular
  fourth no longer hides the other fourths: the `fourth` slot is `fourths`
  minus the pair, and historical sets read that layout (no stored set
  changed reading, by a production check).
  `SectionKindSettings#keep_unrendered` preserves
  settings Setup does not show. A save from a page rendered for another
  pair returns 409 (`layout_changed`).
  Swap models return semantic outcome, option-mark and consequence facts.
  `DailyKindsHelper` owns their localized copy and reads no database state;
  reply facts remain captured at the existing operation point, preserving
  the user lock. See the presentation boundary in the daily-kinds decision.
- **Daily sections setting** (`docs/decisions/daily-sections-setting.md`):
  Setup no longer offers a count. Stored counts and profile validation
  remain for compatibility. A count of 1 to 4 or Automatic has no effect
  on the size of a newly generated set.
- **What the plan did, on the row**
  (`docs/decisions/what-the-plan-did-on-the-row.md`):
  `daily_exercises.plan_notes` records the planned size and reason on every
  plan and the regular pair (`daily_kinds`), plus captured server
  `kind_rungs` (`DailyPlan::Result#notes`). Historical notes may contain
  coverage, shared concept and `brake` fields. Nothing reads `brake` now;
  `DailyExercise#coverage_shown` and `#shared_concept_shown?` still read the
  other two for the dashboard. The server writes notes with
  the producing plan and reads them as stored. Regeneration writes notes
  from the replacement plan.
- **Shared concept on a real struggle**
  (`docs/decisions/shared-concept-on-a-real-struggle.md`): Historical
  multi-section notes may record a shared concept. The dashboard shows the
  line only when both delivered sections carry it and keeps mastery tier
  private.
- **Waiting retention checks** (`docs/decisions/waiting-retention-checks.md`):
  `DailyPlan` reads due checks for every bucket in the user's slice plus the
  generated language's bucket in one query
  (`User#concepts_due_for_retention_check_in`);
  `ConceptMastery.due_for_retention_check` is the one definition of due. A
  check is selected or reserved only when a section today can tag it
  (`DayHosts`); the rest land on `Result#waiting_checks` as `no_slot` or
  `no_host` and are logged.
- **Coverage exception** (`docs/decisions/coverage-exception.md`):
  Historical two-section Automatic days could add a coverage section.
  Preserve that evidence when reading old rows.
- **Competency gate** (`docs/decisions/competency-gate.md`):
  The gate still interprets historical completion, effort, and recovery.
  Grade, effort and overload require current rubric and rung evidence.
  Basic completion and recovery use active core work. Supplementary bug
  hunts stay outside both paths.
- **Pausing generation** (`docs/decisions/pausing-generation.md`):
  `User#paused_generation_at` stops only generation the user didn't ask for
  (cron and the dashboard auto-trigger), never submit or review. A pause has
  a source, `manual` or `automatic` (`GenerationPause`): the hourly hand-out
  pauses an account as `automatic` when `UnopenedSets` (pure) says its last
  `PAUSE_AFTER` sets ended their day unopened and unsaved, and sends no
  notice. It skips that check while a migration is pending
  (`SchemaWait.migrations_pending?`), since the `opened_at` fill may not have
  run. `paused_generation_at` is the authority: a pause with no source
  reads as manual, a source with no pause time is ignored, and no validation
  ties the two columns. `User#pause_generation!` and
  `#clear_generation_pause!` are the only writers, both in the concern; the
  hand-out pauses through `#pause_for_unopened_sets!`, which decides again
  under the user row lock. `PATCH /account/toggle_generation` is the one pause
  action; the Account buttons and the dashboard's automatic-pause line
  (Resume, Keep it paused) post the state they want, and it returns to the
  dashboard only for the fixed name `return_to=dashboard`, never a URL. The
  line is drawn outside `MissingSetState`. `opened_at` means first shown on the
  dashboard, or acknowledged by resuming generation:
  `DailyExercise#mark_opened!` stamps it once when the dashboard shows a
  finished set to its owner, and every resume stamps the sets that count as
  unopened (`DailyExercise.acknowledge_unopened!`, in the transaction that
  clears the pause), so a resume gives three fresh chances. "Keep it paused"
  acknowledges nothing, and neither does a resume on an account that is not
  paused. `DailyExercise.unopened_before` and
  `UnopenedSets.unopened?` are one rule, held equal by a spec. The key hold is a separate rule
  (`.claude/rules/providers.md`). A held unsubmitted set and its draft response move to
  today (`User#carry_held_set_forward!`, `#recover_held_set`) under
  `DailyExercise#with_response_locked`, clearing both regeneration columns
  and taking a queued or running Add's date along; a
  submitted response ends the move, and it is skipped when today already has a
  set. At most one set carries forward, so an older stray still breaks
  `#current_streak`, and re-pausing never moves the `#held_exercise` floor.
  A manual pause re-dates an unsubmitted overrun set and its draft to the
  pause day under the same locks (`GenerationPause#hold_overrun_set`), so
  the pause holds the set that was current; an automatic pause moves
  nothing. A set that fails a check other than its date stays put, with a
  warning, and the pause still lands.
  A running account's open set is otherwise never moved: it stays current where it
  sits until submitted or replaced, and the dashboard waits for
  `ScheduledGeneration.due?` before generating past it (the "A running
  account's set left open past midnight" section of the same doc).
- **Personalization loop** (`docs/decisions/personalization-loop.md`):
  `DailyResponse#assessed_sections` requires submitted, answered, validly
  graded sections; valid partial reviews contribute immediately.
  `AdaptationHistory.recent` filters before each consumer's unchanged count
  window. Completion requires every answered active section assessed, with
  skips owing no walkthrough. Unknown completion is absent, never zero.
  Delivered/scheduled rotation history stays independent of performance.
  `User#recent_performance` and `#recent_delivered_content` feed separate
  assessment and repetition-only prompt inputs. Reinforcement resolves only
  eligible hostable evidence; explicit drills remain independent.
  A skipped, due retention check is
  deferred one interval without changing tier, streak or rating, and only for
  a concept answered nowhere on that response.

Add selects one explicitly requested eligible kind through the ordinary
planner and quality pipeline. It preserves the automatic sequence and records
only committed added-kind service. See [On-demand additions](../../docs/decisions/on-demand-exercise-additions.md).

An explicit Authentic PR Review or Bug Hunt Add occupies the regular Code
Review slot. Plan its format before assigning the concept and keep its
private case or trap through the existing judge retries. Only a matching
judged section may commit. A requested Bug Hunt is a `bug_hunt` day for that
one exercise, weekday or not, so it receives no assigned concept; a plain
Code Review Add rolls the ordinary modes on any day.

A learner can choose the Code Review type (application code, test file,
schema review, multi-file, PR Review) in Add or as a standing choice in
Setup (`users.section_kind_variants`, empty for Automatic). `DailyPlan.for`
asks `DailyPlan::CodeReviewFormat` for the format: an Add request first,
then a planted Code Review finding, which gets one application code file
with no `RealSource` excerpt, then the standing choice when it fits the day,
and otherwise the automatic roll. A chosen format applies only to a plan
that holds its kind, so a day, Add or regeneration of another kind carries
the automatic format; the format is asked again once the final kinds are
known, on both of `.for`'s exits. The standing choice, and since
2026-12-21 the automatic roll, gives way only on the day the finding is
planted. One owed maintenance turn goes ahead of the finding only when
the day's own format, standing or rolled, can serve it, and it is carried
in that format; a check the format can't host stays owed and the finding
is planted. On any other day a
learner with no choice plans exactly as before
([Every level](../../docs/decisions/multi-file-code-review.md)). A chosen type sets
`variant_resolved`, so draft time never turns it into PR Review. The
standing choice comes from the captured settings and the level from the
captured `kind_rungs`, so `DailyPlan` still reads no `KindDifficulty`. A
plain Code Review Add follows the standing choice. See
[Choosing the type](../../docs/decisions/code-review-content-modes.md#choosing-the-type-2026-12-10).

A System Design, Debugging, Pattern or Architecture section is Guided or
Independent, and `DailyPlan::SupportMode` is the one authority for which: an Add request,
then Independent for a section the plan targets (`Result#targets?`: an
assignment, a finding, or a reinforcement or retention entry on its track,
matched by kind when the entry names one), then the standing
choice from the captured settings, then the rung's default from the
captured `kind_rungs` (Guided at junior, until the captured
`guided_passes` shows `GUIDED_PASSES_TO_INDEPENDENT` passing Guided
sections of that kind in a row; `GuidedPasses`). `GUIDED_RUNGS` holds
for every kind; no kind overrides it (slice D of CG-03.3 removed the
hook). `Result#select_delivery_variant`
applies it before its early return for a resolved Code Review type, so a
chosen Code Review type never skips it. `CodeReviewFormat` only carries
the Add request through. See
[Which mode a section gets](../../docs/decisions/system-design-and-debugging.md#which-mode-a-section-gets).
Pattern and Architecture offer both modes in Add and Setup since CG-03.3
slice D, through their `addition_variants` and `standing_variants`; see
[Slice D](../../docs/decisions/system-design-and-debugging.md#slice-d-pattern-and-architecture-offered-2026-12-14).
Before those inputs, a kind's `.guided_format?(plan:)` can rule Guided
out for a type the learner chose, which makes the section Independent;
for Code Review that is Bug Hunt alone. It runs before the
delivery-variant roll, so on an automatic day the mode stands and the
roll can land any format a kind has steps for. Code Review keeps its type in the variant
slot, so its standing mode comes from `users.section_kind_support_modes`
(`ExerciseSection.support_choice_apart?`); `SupportMode.standing` reads
it from the captured settings. Code Review's Guided mode is offered for
the single-file types since CG-03.4 slice D and for multi-file and PR
Review since slice E3, chosen in Setup only. See
[Guided Code Review](../../docs/decisions/system-design-and-debugging.md#guided-code-review-cg-034).
An Independent System Design section can start, host and resolve a
finding; a Guided one can do none of these, since it is not mastery
evidence. `.finding_host?` never reads the support mode: the planted
finding reaches `Result#targets?`, which makes the section Independent. See
[Findings](../../docs/decisions/system-design-and-debugging.md#findings).

`debugging` is a fourth kind (`ExerciseSection.fourths`) and hosts its own
bucket on the fourth track: retention checks, reinforcement and drills.
`SupportMode` covers it with the same rule, so a target forces Independent
and Guided is the junior default. Only an Independent Debugging section
hosts or resolves a finding, and it has no immediate attempt
(`.immediate_finding?` is false, read by `ImmediateFindingPlan.eligible?`).
A hidden-concept kind hosts no main-track bucket unless it is a fourth
kind (`day_hosts_spec`). See
[Debugging for learners](../../docs/decisions/system-design-and-debugging.md#debugging-for-learners-cg-0114).

A learner's accepted finding retains its original reviewed source independently of
the grade-derived practice requests on ConceptMastery. Schedule only a newly
captured automatic starter, preserving the source, the learner's language and
difficulty settings, and outstanding maintenance. Before submission, explain
a finding follow-up only on its verified delivered section. Keep the target
reasoning private. An explicit Add may choose
a kind excluded from automatic rotation for that set. See
[Finding-specific practice](../../docs/decisions/finding-specific-practice.md).

For new generation, recent performance, concept reinforcement and the
schedule's struggle evidence use the latest learner difficulty correction
for each eligible section. Grade retries, mastery and promotion evidence
keep their submitted inputs. See [Post-review self-rating revisions](../../docs/decisions/post-review-self-rating-revisions.md).

Exclude a contested original claim from new finding-specific practice and
Recall objectives. Recheck targeted work before delivery. Conventional
protected practice can keep its grade-based request and use another
undisputed point for optional guidance. See [Review objections](../../docs/decisions/review-objections.md).
