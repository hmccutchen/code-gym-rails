---
paths:
  - "app/models/**"
  - "db/**"
---

# Models

A learner can save one optional training focus on the existing user row. Only an
explicit choice in Setup may replace an older list of focus areas. Advance
`training_focus_revision` with each change under the owner lock, including a
clear. A current, unchanged save preserves the counter. See
[Training focus](../../docs/decisions/training-focus.md).

A finding practice belongs to its source response. Its original finding identity,
criterion, evidence and owner stay fixed. Use `FindingPractice#current_source` for new work and
`#graded_source` to verify work already delivered. See
[Finding-specific practice](../../docs/decisions/finding-specific-practice.md).

Each finding owns at most one immediate attempt. Once set, its judged artifact, target, submitted answer and result stay frozen. The database deletes the attempt with its finding. Daily mastery, retention and difficulty readers use the original daily records.

Learner difficulty corrections belong in `section_rating_revisions`, owned
through the response. Keep submitted `section_ratings` available to grading
and mastery replay. See [Post-review self-rating revisions](../../docs/decisions/post-review-self-rating-revisions.md).

Generated exercise plan notes also carry a server-owned `kind_rungs` input
snapshot captured once for ingest and retries. The workload fold reads it
without consulting current profile settings. Missing legacy maps use
observed-rung fallback. Mastery receipt and suffix formats belong to
`DailyResponse` and `ConceptMastery::Reconciliation`, respectively; only
exact `{}` is unused. See `docs/decisions/daily-mastery-reconciliation.md`.
Retiring or renaming kinds, or changing grade/self-rating/tier tokens or
semantics, must preserve compatibility or deliberately migrate both durable
receipt tokens and open suffix data/policy before rollout. Frozen decoding
alone does not preserve replay semantics.

`ConceptMastery.practice_requests` is non-null jsonb, default `{}`, keyed by
kind with closed mode, source response ID and original operation timestamp.
P-C introduced compatible readers after P-S; P-A enables initiation after the P-C deployment gate.
Version-2 receipts and mixed-policy journals preserve enrollment after
compaction. `DailyExercise.plan_notes["practice_schedule"]` holds format-1,
policy-2 continuation and assignment metadata. Missing legacy notes are
safe; malformed nonempty state fails closed. See
`docs/decisions/protected-practice-opportunities.md`.


`DailyExercise.opened_at`, `User.generation_pause_source` and
`User.generation_account_failures` shipped one release ahead of the code
that uses them, because the worker can start before the web service has
migrated (`.claude/rules/deployment.md`, Migrations).
`AddUnopenedSetPauseColumns` filled `opened_at` with `created_at` on every
set that existed then and marked every paused account `manual`;
`RepeatUnopenedSetPauseFills` repeats both fills for rows written in
between, as `docs/decisions/tracks.md` records for `track_chosen_at`. What
reads and writes each column:

- `opened_at`: the first time the set was shown on the dashboard, or the
  time a resume acknowledged it. Written once by `DailyExercise#mark_opened!`,
  when the dashboard shows a finished set to its owner, and by
  `DailyExercise.acknowledge_unopened!`, which `#clear_generation_pause!`
  runs on the user's unopened sets dated before today. A count of sets
  opened therefore overcounts slightly for an account that was paused and
  resumed. Read by
  `DailyExercise.latest_openings` for `UnopenedSets`. A set created by
  current code starts with none.
- `generation_pause_source`: written by `User#pause_generation!` and cleared
  by `#clear_generation_pause!`, which `#resume_generation!` calls. Read by `#generation_pause_kind` and
  `#generation_paused_automatically?`, which treat `paused_generation_at` as
  the authority, so no validation ties the two columns.
- `generation_account_failures`: raised by `User#record_generation_failure!`
  for a kind in `KeyHold::KINDS`, set to zero by
  `#record_generation_success!` and `#store_api_key`, and by
  `#remove_api_key` and `#use_provider` when they change the provider in
  use. Read by
  `ScheduledGeneration.users`.

`docs/decisions/pausing-generation.md` has the rules.

`DailyExercise.plan_notes["draft_revision"]` is a server-owned answer-reset
counter, absent until the first Start over. `DailyExercise#start_over!`
advances it atomically with deleting the response; `#draft_scope` reads it.
It does not change generation timestamps or planning facts.

The model-routing schema reserves nullable `users.ai_model_preferences`,
`users.provider_credential_revisions` and `users.generation_failure_route`
JSONB fields, and `api_usages.requested_model`. The deployment sequence and
field ownership are in `docs/decisions/multi-provider-model-routing.md`.

| Model             | Key fields                                                                                                |
| ----------------- | --------------------------------------------------------------------------------------------------------- |
| `User`          | email, skill_level, focus_areas (jsonb), training_focus_revision (bigint), api_keys (encrypted JSON map of provider to key), provider (the one in use), language, daily_section_count (nullable integer; nil = Automatic), reminder_level (enum: none/ready/ready_and_nudges, default none), anonymized_at (nullable — set by `User#anonymize!`, which account deletion no longer calls; kept, with `User.active`, until the accounts anonymized before 2026-11-11 are cleaned up and a later change drops it), section_kind_weights (jsonb, default {}), excluded_section_kinds (jsonb, default []), section_kind_levels (jsonb, default {}), locked_section_kinds (jsonb, default []), level_suggestion_cutoffs (non-null jsonb, default {}), level_suggestions (boolean, default true), level_suggestion_answers (integer, default 0), daily_section_kinds (jsonb, default []: the user's daily kinds in place order, the pair then up to two chosen extra sections; empty = `DailyKinds::DEFAULT`), track_chosen_at (nullable datetime: set when the welcome track choice is recorded; for accounts that predate it, their creation time, so it is a flag, not a clock; null means no decision was recorded, not that the account is undecided), login_code_digest / login_code_sent_at / login_code_attempts (the emailed sign-in code), otp_secret (encrypted) / consumed_timestep (last accepted TOTP step) / otp_backup_codes (bcrypt digests of unused recovery codes) / two_factor_enabled_at (nil = authenticator off), second_factor_challenge_at / second_factor_challenge_failures (the pending sign-in challenge and its wrong codes), second_factor_failures / second_factor_failures_since (the 24-hour cap on wrong codes), sessions_valid_after (a session signed in before this counts as signed out), generating_since (nullable datetime: the claim a running `GenerateDailyExercisesJob` holds on the user, declared with `Claimable` and stale after `User::GENERATION_STALE_AFTER`), generation_pause_source (nullable string, no default: `manual` or `automatic` while paused, and `paused_generation_at` is the authority for whether it is), generation_account_failures (integer, default 0: generation failures in a row the provider put down to a bad key or no credit; `KeyHold::AFTER` of them hold the schedule) and key_saved_times (non-null jsonb, default {}: provider key to the ISO 8601 time its API key was saved; a provider with no entry was saved before the column existed. `User#store_api_key` writes an entry and `#remove_api_key` deletes one, each in the same assignment as `api_keys`; `#provider_after_removing` reads it to pick the key that takes over; `#anonymize!` clears it), learner_notes_enabled (boolean, default false: the account's Learner notes setting, written by `User#write_learner_notes_setting!` under the user row lock and read through `LearnerNotes.on_for?`), section_kind_variants (non-null jsonb, default {}: kind key to the standing type Setup saved, such as `{"code_review" => "test_file"}`; empty means Automatic. Written through `ProfileUpdate` and checked by `SectionKindSettings`; `DailyPlan` reads it only from the captured `PracticeGeneration::SETTINGS`), section_kind_support_modes (non-null jsonb, default {}: kind key to the standing `guided` or `independent` mode for a kind whose variant slot holds something else, `ExerciseSection.support_choice_apart?`, so far only Code Review. Written through `ProfileUpdate` and checked by `SectionKindSettings`; `DailyPlan::SupportMode.standing` reads it only from the captured `PracticeGeneration::SETTINGS`. Setup's "Support for Code Review" select writes it) |
| `DailyExercise` | user_id, date, section_order (nullable JSONB ordered list of active section keys), problem_set (jsonb: code_review, design_comparison, pattern, a rotating third key, a rotating fourth key; at most four of them per day), language, generated_at, regenerated_at, dropped_sections (jsonb), plan_notes (jsonb, default {}: what the plan did — `daily_kinds`, `size`, `coverage`, `shared_concept` — plus `reminders`, how many open learner reminders a new daily set was offered and how many of each kind it used, counts only, and `learner_extraction`, the set's learner notes ledger of text-free counts (`attempts`, `closed_at`, `reply_attempts`, and `forgotten_at`, the time Delete all last ran), written only by `LearnerExtraction` under the exercise row lock, merging only that key, and dropped on Start over), opened_at (nullable datetime: the first time the dashboard showed the finished set to its owner, or the time a resume of generation acknowledged it unopened; a set from before the column holds its created_at) |
| `DailyResponse` | user_id, daily_exercise_id, answers (jsonb), section_ratings (jsonb, per-section self-rating), ai_review (jsonb), review_provider (which provider wrote the review), concept_tags (jsonb), mastery_application (non-null jsonb, default {}: durable v1/v2 receipt with legacy/processed section keys, once-only core-session flag and skip identities; v2 pins policy 2 and retains enrollment after suffix compaction), debugging_stages (non-null jsonb, default {}: per Debugging section, the stage answers frozen in order, read and written by `DebuggingStages`, whose `#freeze_debugging_stage!` appends under `DailyExercise#with_response_locked`; submit freezes the open stage), section_aids (non-null jsonb, default {}: the help used before submitting, `{"sections": {key: {hint, reference, duck_turns, duck_cleared}}, "recorded": true}`, read and built by `SectionAids`; autosave, rating and submit write `hint` and `reference` through `DailyResponse#merge_draft_aids`, add-only, and submit writes the Duck counts and `recorded` through `#record_aids_on_submit`; `FindingReviewEvidence.for` reads it for display, see `docs/decisions/targeted-teaching.md`) |
| `ExerciseAddition` | daily_exercise_id, request_uuid (unique per exercise), kind, requested_variant (nullable, database permits `pr_review`, `bug_hunt`, `application_code`, `test_file`, `schema_review` or `multi_file` only with `code_review`, and each Guided or Independent key only with its own kind, `system_design`, `debugging`, `pattern` or `architecture`; the model accepts only offered kinds and variants), draft_scope, date, status (one queued or running request per exercise), claimed_at (nullable); deleted with the exercise |
| `ReviewObjection` | Response-owned objection with the original section, missed index, grade, claim text and learner explanation. See [Review objections](../../docs/decisions/review-objections.md). |
| `SectionRatingRevision` | One dated post-review learner rating correction, owned through the response and keyed by section. |
| `FindingPractice` | Source response, section, essential gap index, immutable finding identity, criterion version, declared concept and bucket, evidence excerpts, decision status and scheduled time. Ownership follows the source response. |
| `FindingPracticeAttempt` | One immediate application per finding, with the language, claim, judged task, frozen answer and focused result. |
| `DailyRecall` | user_id, daily_exercise_id, date (account-local and unique per user), source (static or dynamic), immutable question_id and question_version, optional immutable generated question_payload, status, selected_choice and result (correct/incorrect on answer), draft_scope and manifest_revision (original exercise snapshot), selected_at, first exposed_at, completed_at, created_at and updated_at. Dynamic preparation can be pending, running, ready or unavailable before exposure; `DailyRecallPreparation` writes running rows and deletes one whose question failed. Existing offer outcomes are answered, uncertain, skipped and invalidated. Deleted before the exercise in account deletion. |
| `ApiUsage`      | user_id, tokens_in, tokens_out, purpose, date, model, cache_read_tokens, cache_write_tokens (the last three null on rows written before they existed) |
| `AccountData` | table `provider_model_catalogs`: schema-only storage for native model discovery. One row per user and provider, with credential revision, last-good entries, refresh status, claim and timing. The user foreign key cascades on deletion. |
| `ConceptMastery` | user_id, concept, language, tier (standard/reduced/paused), streak, last_rating, mastered_at, retention_interval_days, next_retention_check_on, drilled_at, drill_group, cooldown_remaining, practice_requests (non-null jsonb, default {}, per-kind mode/source/time), review_reconciliation (non-null jsonb, default {}: v1 nine-field or v2 extended baseline and ordered review/session/skip/drill correction suffix, retained from the earliest pending contribution) — one user's standing on one concept; `record_review!` and `ConceptDrills` route every write through pure policy dispatch and reconciliation |
| `ReviewFollowUp` | daily_response_id, section, role (user/assistant), content — one message of a follow-up conversation under a review; deleted with the account (`AccountData::FATES`) |
| `RecognitionGuide` | user_id (non-null fk; the owner, see `docs/decisions/learn-content-per-user.md`), group_key (unique per user), questions, contrast, misfires — a guide that teaches a way of looking, one per group for each user |
| `SuggestedConcept` | language, normalized_name, display_name, occurrences, first_seen_at, last_seen_at, status (pending/promoted/dismissed), reviewed_by_id, reviewed_at — a concept tag the provider invented, held for an admin and never added to a vocabulary on its own |
| `PushSubscription` | user_id, endpoint (unique), p256dh_key, auth_key, last_delivered_at — one browser install; transport for the reminder, never intent |
| `FeaturedConcept` | user_id, week_of (the Monday, in the user's zone), bucket, concept — unique on user_id and week_of; one row per week a user had a concept to feature |
| `DuckThread` | user_id, daily_exercise_id (unique), draft_scope (the exercise's scope when written; a mismatch reads as empty), threads (jsonb keyed by section: turns, version, cleared; an assistant turn may carry `point`, its parsed label, only while `DUCK_NARROWING` is on, `#turns_for` never returns it, and only `#turns_for_duck` writes it back, for the duck's own history) |
| `LearnerNote` | user_id, daily_exercise_id (unique), body (nullable text: the note), question_key, explain_section, explain_concept, explain_phrasing (nullable strings: the explain question asked), explanation (nullable text), explanation_reply (nullable jsonb: the short feedback on the explanation), reply_requested_at (the reply's `Claimable` claim); extract_attempts, extracted_at and reply_attempts are unused since 2026-11-18 (in `ignored_columns`; nothing reads or writes them, and a later release drops them), their counts now kept on the set as `DailyExercise.plan_notes["learner_extraction"]` — one row per set, deleted with it; the body and question key hold historical notes, the explanation and its pick are written by `.save_explanation!`, and both are read by submitted Today, Account and `ExtractLearnerItemsJob`, which never creates a row; `explanation_reply` and `reply_requested_at` are written by `LearnerExplanationsController#reply` through `#start_reply!` and `#finish_reply!`, and read by nothing but the explain box; deleted by `.forget_set!` when its set is regenerated or started over, by `.remove!` once neither a note nor an explanation is left and by `.remove_all!` from the Account page, swept by `SweepLearnerNotesJob` once its set is older than `KEPT_FOR`; deleted with the account (`AccountData::FATES`) |
| `LearnerItem` | user_id, concept, bucket, kind (term/misconception/concept), label (one line, at most 160 characters), term (term items only), evidence (jsonb, at most 5 references of date, source and section), came_up_on (jsonb, at most 10 distinct dates), status (open/used/dismissed/expired, default open), expires_on, used_on, closed_on, returned_after, reopened_at; a partial unique index allows one open row per user, bucket, concept, kind and lower-cased term — new rows are written only by `LearnerItem.merge!`; a new daily set closes the ones it used (`.close_used!`, status `used`, `used_on` and `closed_on` the set's date); every writer (the merge, `.close_used!`, `.dismiss!`, `.remove!`, `.forget_citing!`) takes the user row lock; closed rows are swept by `SweepLearnerNotesJob` `KEPT_AFTER_CLOSE` after `closed_on`; deleted with the account (`AccountData::FATES`) |
| `LevelSuggestionEvent` | user_id, kind, action (applied/dismissed/removed), source (suggestion/setup_edit/skill_level_edit, applied rows only), from_level, to_level, window_size, favourable, too_hard_latest3, newest_result_on |
| `DailyKindSwapEvent` | table `daily_kind_swaps`: user_id, place (0-based), from_kind, to_kind, today_section (unanswered/answered/submitted/not_in_set/no_set), planned_size (the `plan_notes["size"]` of today's set, or of a paused user's held set not yet moved to today; null for no_set or an unrecorded size), size_setting (`daily_section_count` at the swap; null = Automatic) — one row per saved swap |
| `ConceptReference` | user_id (non-null fk; the owner, see `docs/decisions/learn-content-per-user.md`), concept, language (unique per user), tagline, explanation, code_example, senior_lens, guide_plain_language, guide_worked_example, guide_pitfalls, ladder_junior, ladder_mid_level, ladder_senior, ladder_principal_engineer, lesson, generation_version — one reference per concept for each user; `.claude/rules/learn.md` owns its rules |
| `JudgeSolve` | one row per blind judge pass on a design comparison: user_id, daily_exercise_id, set_generated_at (all null only for synthetic), source (live/replay/synthetic), section, attempt, edit_check, shipped, never_shown_reason (replaced_by_retry/section_dropped, live unshipped rows only), edit_reverted, revert_reason, rung, locked, concept, judge_status, judge_pick, key_better, matched (null = unsolved), unsolved_reason, unsolved_detail, judged_section (jsonb, with its answer_key), section_digest, judge_provider, judge_model, draft_model, app_revision, human_call (checked against matched), human_note, human_called_at. Every page reads content through `JudgeSolve.readable` (hidden unless proven: synthetic, a never_shown_reason, or that row's own section reviewed on the set it belongs to); `docs/decisions/design-comparison-the-second-fixed-section.md` |

`ConceptReference` (owned per user since L2; see `.claude/rules/learn.md`)
also carries `guide_plain_language`, `guide_worked_example`,
`guide_pitfalls` (all nullable text). `ConceptReference#guide?` — all three
guide fields present — is the single authority for "does this row carry a
guide". It also
carries `ladder_junior`, `ladder_mid_level`, `ladder_senior`,
`ladder_principal_engineer` (all nullable text), and `ConceptReference#ladder?`
— every ladder field present, one per rung in `KindDifficulty::LEVELS`, derived from the field list the same way `#guide?` is — is the
authority for "does this row carry the difficulty ladder"; `#complete?` is
`guide? && ladder?`. It also carries `lesson` (nullable jsonb): the short
lesson the Learn page shows, in `ConceptLesson`'s shape. `#lesson?` says
whether a row has one. It reads through `#usable_lesson`, so a stored value
with no part the page can show counts as none. It stays out of
`#complete?`, so the ladder poll and `LadderCoverage` never wait on it; `#fully_written?` is `complete? &&
lesson?`, the check `GenerateConceptReferenceJob` skips a row on.
`#reference_text?` — every `REFERENCE_FIELDS` field present — is the authority
for "does this row carry the text a ladder-only write keeps", and
`#ladder_addable?` (`reference_text? && !ladder?`) is the one predicate both
Learn's ladder offer and `.ladder_wanted?` check.

`generation_version` advances on each successful generation write, even when
the provider returns unchanged text or an incomplete ladder. Learn polls that
counter to distinguish a completed rewrite from queued work; `updated_at` and
content equality cannot do that because an unrelated update changes the
timestamp and a valid generation may leave the prose unchanged. Failed calls and skipped
rewrites do not advance it.

`GenerateConceptReferenceJob` uses Solid Queue's per-priority/user/concept/language
concurrency permit with `on_conflict: :discard`. One user's refresh modes
share the permit because they write the same row; another user's job has a
permit of its own, since it writes that user's row. A click and a bulk press
for the same row hold separate permits, and the job's run-time claim
(`AdvisoryLock`) keeps the two from both calling the provider. A refresh
carries the `generation_version` the user saw when it was queued
(`seen_version`, from `.queue_rewrites`); under the claim, one whose version
the row has moved past skips the call, so a press queued before a click does
not call again after the click's write. Overlapping jobs at one priority are
discarded rather than blocked: a blocked job could make another billed call
immediately after an incomplete result. Finishing or failing releases the
permit, so a later explicit retry remains possible. Its expiry derives from
the reference call budget, and the dispatcher recovers expired permits after
an interrupted worker. That lease includes queue time; it does not guarantee
deduplication beyond its expiry. An expired permit or a direct `perform_now`
bypasses only the permit and still takes the claim; the row lock guards
writes from an older worker that takes no claim during a deploy.
`GenerateRecognitionGuideJob` keys its permit on user and group key the same
way, so one user's overlapping job is discarded and a teammate's never is.

Exercise mix autosaves update the open form without navigating.
`ExerciseMixLadders` supplies the same guidance counts and labels to the initial
Setup render and preference-save responses, including stale-tab corrections.
The client applies the response for its latest edit and keeps guidance
preparation disabled until pending saves finish. Preparing guidance is
optional: difficulty targets already apply without it, and the action writes
concept-specific difficulty descriptions for future generation, not a new set.

ExerciseAddition uses its existing UUID, status and claimed_at fields for Add.
Queued/running status blocks conflicting set mutations until advisory-locked
recovery or completion. DailyExercise.manifest_revision is active manifest
length. See [On-demand additions](../../docs/decisions/on-demand-exercise-additions.md).
