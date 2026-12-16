# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_16_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "api_usages", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.string "purpose", null: false
    t.integer "tokens_in", default: 0, null: false
    t.integer "tokens_out", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.string "model"
    t.integer "cache_read_tokens"
    t.integer "cache_write_tokens"
    t.string "provider"
    t.integer "http_status"
    t.string "failure"
    t.string "quota_id"
    t.decimal "cost_usd", precision: 14, scale: 8
    t.string "requested_model"
    t.index ["user_id", "date"], name: "index_api_usages_on_user_id_and_date"
    t.index ["user_id"], name: "index_api_usages_on_user_id"
  end

  create_table "concept_masteries", force: :cascade do |t|
    t.string "concept", null: false
    t.integer "cooldown_remaining", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "drill_group"
    t.datetime "drilled_at"
    t.string "language", null: false
    t.string "last_rating"
    t.datetime "mastered_at"
    t.date "next_retention_check_on"
    t.integer "retention_interval_days"
    t.integer "streak", default: 0, null: false
    t.integer "tier", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.jsonb "review_reconciliation", default: {}, null: false
    t.jsonb "practice_requests", default: {}, null: false
    t.index ["user_id", "concept", "language"], name: "index_concept_masteries_on_user_id_and_concept_and_language", unique: true
    t.index ["user_id", "next_retention_check_on"], name: "index_concept_masteries_on_user_id_and_next_retention_check_on"
    t.index ["user_id"], name: "index_concept_masteries_on_user_id"
  end

  create_table "concept_references", force: :cascade do |t|
    t.text "code_example"
    t.string "concept", null: false
    t.datetime "created_at", null: false
    t.text "explanation"
    t.bigint "generation_version", default: 0, null: false
    t.text "guide_pitfalls"
    t.text "guide_plain_language"
    t.text "guide_worked_example"
    t.text "ladder_junior"
    t.text "ladder_principal_engineer"
    t.text "ladder_senior"
    t.string "language", null: false
    t.text "senior_lens"
    t.text "tagline"
    t.datetime "updated_at", null: false
    t.jsonb "lesson"
    t.text "ladder_mid_level"
    t.bigint "user_id", null: false
    t.index ["user_id", "concept", "language"], name: "index_concept_references_on_user_id_and_concept_and_language", unique: true
  end

  create_table "daily_exercises", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.jsonb "dropped_sections", default: [], null: false
    t.datetime "generated_at", null: false
    t.string "language", default: "ruby_rails", null: false
    t.jsonb "problem_set", default: {}, null: false
    t.datetime "regenerated_at"
    t.datetime "regenerating_since"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.jsonb "plan_notes", default: {}, null: false
    t.datetime "opened_at"
    t.jsonb "section_order"
    t.index ["user_id", "date"], name: "index_daily_exercises_on_user_id_and_date", unique: true
    t.index ["user_id"], name: "index_daily_exercises_on_user_id"
  end

  create_table "daily_kind_swaps", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.integer "place", null: false
    t.string "from_kind", null: false
    t.string "to_kind", null: false
    t.string "today_section", null: false
    t.integer "planned_size"
    t.integer "size_setting"
    t.datetime "created_at", null: false
    t.index ["user_id"], name: "index_daily_kind_swaps_on_user_id"
  end

  create_table "daily_recalls", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "daily_exercise_id", null: false
    t.date "date", null: false
    t.string "question_id", null: false
    t.integer "question_version", null: false
    t.string "status", default: "offered", null: false
    t.string "selected_choice"
    t.string "result"
    t.string "draft_scope", null: false
    t.integer "manifest_revision", null: false
    t.datetime "selected_at"
    t.datetime "exposed_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "source", default: "static", null: false
    t.jsonb "question_payload"
    t.index ["daily_exercise_id"], name: "index_daily_recalls_on_daily_exercise_id"
    t.index ["user_id", "date"], name: "index_daily_recalls_on_user_id_and_date", unique: true
    t.check_constraint "\nCASE source\n    WHEN 'static'::text THEN (status::text = ANY (ARRAY['offered'::character varying::text, 'answered'::character varying::text, 'uncertain'::character varying::text, 'skipped'::character varying::text, 'invalidated'::character varying::text])) AND selected_at IS NOT NULL AND exposed_at IS NOT NULL AND question_payload IS NULL\n    WHEN 'dynamic'::text THEN\n    CASE status\n        WHEN 'pending'::text THEN selected_at IS NULL AND exposed_at IS NULL AND completed_at IS NULL AND question_payload IS NULL\n        WHEN 'running'::text THEN exposed_at IS NULL AND completed_at IS NULL AND question_payload IS NULL\n        WHEN 'ready'::text THEN selected_at IS NOT NULL AND exposed_at IS NULL AND completed_at IS NULL AND jsonb_typeof(question_payload) = 'object'::text\n        WHEN 'unavailable'::text THEN exposed_at IS NULL AND completed_at IS NOT NULL AND (question_payload IS NULL OR selected_at IS NOT NULL AND jsonb_typeof(question_payload) = 'object'::text)\n        ELSE (status::text = ANY (ARRAY['offered'::character varying::text, 'answered'::character varying::text, 'uncertain'::character varying::text, 'skipped'::character varying::text, 'invalidated'::character varying::text])) AND selected_at IS NOT NULL AND exposed_at IS NOT NULL AND jsonb_typeof(question_payload) = 'object'::text AND (status::text = 'offered'::text) = (completed_at IS NULL)\n    END AND\n    CASE status\n        WHEN 'answered'::text THEN selected_choice IS NOT NULL AND result IS NOT NULL\n        ELSE selected_choice IS NULL AND result IS NULL\n    END\n    ELSE false\nEND IS TRUE", name: "daily_recalls_record_shape"
    t.check_constraint "question_version > 0 AND manifest_revision > 0", name: "daily_recalls_versions"
    t.check_constraint "result IS NULL OR (result::text = ANY (ARRAY['correct'::character varying, 'incorrect'::character varying]::text[]))", name: "daily_recalls_result"
  end

  create_table "daily_responses", force: :cascade do |t|
    t.jsonb "ai_review"
    t.jsonb "answers", default: {}, null: false
    t.jsonb "concept_tags", default: {}, null: false
    t.datetime "created_at", null: false
    t.bigint "daily_exercise_id", null: false
    t.date "date", null: false
    t.jsonb "pseudocode_rounds", default: {}, null: false
    t.jsonb "review_alternates", default: {}, null: false
    t.jsonb "review_errors", default: {}, null: false
    t.datetime "reviewing_since"
    t.jsonb "section_ratings", default: {}, null: false
    t.datetime "submitted_at"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.string "review_provider"
    t.jsonb "mastery_application", default: {}, null: false
    t.jsonb "debugging_stages", default: {}, null: false
    t.jsonb "section_aids", default: {}, null: false
    t.index ["daily_exercise_id"], name: "index_daily_responses_on_daily_exercise_id", unique: true
    t.index ["user_id", "date"], name: "index_daily_responses_on_user_id_and_date", unique: true
    t.index ["user_id"], name: "index_daily_responses_on_user_id"
  end

  create_table "duck_threads", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "daily_exercise_id", null: false
    t.string "draft_scope", null: false
    t.jsonb "threads", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["daily_exercise_id"], name: "index_duck_threads_on_daily_exercise_id", unique: true
    t.index ["user_id"], name: "index_duck_threads_on_user_id"
  end

  create_table "exercise_additions", force: :cascade do |t|
    t.bigint "daily_exercise_id", null: false
    t.uuid "request_uuid", null: false
    t.string "kind", null: false
    t.string "draft_scope", null: false
    t.date "date", null: false
    t.string "status", default: "queued", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "requested_variant"
    t.index ["daily_exercise_id", "request_uuid"], name: "index_exercise_additions_on_daily_exercise_id_and_request_uuid", unique: true
    t.index ["daily_exercise_id"], name: "index_exercise_additions_one_active_per_exercise", unique: true, where: "((status)::text = ANY ((ARRAY['queued'::character varying, 'running'::character varying])::text[]))"
    t.check_constraint "requested_variant IS NULL OR kind::text = 'code_review'::text AND (requested_variant::text = ANY (ARRAY['pr_review'::character varying, 'bug_hunt'::character varying, 'application_code'::character varying, 'test_file'::character varying, 'schema_review'::character varying, 'multi_file'::character varying]::text[])) OR kind::text = 'system_design'::text AND (requested_variant::text = ANY (ARRAY['system_design_guided'::character varying, 'system_design_independent'::character varying]::text[])) OR kind::text = 'debugging'::text AND (requested_variant::text = ANY (ARRAY['debugging_guided'::character varying, 'debugging_independent'::character varying]::text[])) OR kind::text = 'pattern'::text AND (requested_variant::text = ANY (ARRAY['pattern_guided'::character varying, 'pattern_independent'::character varying]::text[])) OR kind::text = 'architecture'::text AND (requested_variant::text = ANY (ARRAY['architecture_guided'::character varying, 'architecture_independent'::character varying]::text[]))", name: "exercise_additions_requested_variant"
    t.check_constraint "status::text = ANY (ARRAY['queued'::character varying, 'running'::character varying, 'succeeded'::character varying, 'failed'::character varying]::text[])", name: "exercise_additions_status"
  end

  create_table "featured_concepts", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "week_of", null: false
    t.string "bucket", null: false
    t.string "concept", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "week_of"], name: "index_featured_concepts_on_user_id_and_week_of", unique: true
  end

  create_table "finding_practice_attempts", force: :cascade do |t|
    t.bigint "finding_practice_id", null: false
    t.string "status", null: false
    t.string "language", null: false
    t.datetime "claimed_at"
    t.jsonb "artifact"
    t.jsonb "target"
    t.string "answer", limit: 12000
    t.jsonb "result"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["finding_practice_id"], name: "index_finding_practice_attempts_on_finding_practice_id", unique: true
    t.check_constraint "(claimed_at IS NOT NULL) = (status::text = ANY (ARRAY['generating'::character varying, 'grading'::character varying]::text[]))", name: "finding_attempts_claim"
    t.check_constraint "\nCASE\n    WHEN status::text = 'completed'::text THEN jsonb_typeof(result) = 'object'::text AND result <> '{}'::jsonb\n    ELSE result IS NULL\nEND IS TRUE", name: "finding_attempts_result"
    t.check_constraint "\nCASE\n    WHEN status::text = ANY (ARRAY['generating'::character varying, 'generation_failed'::character varying]::text[]) THEN artifact IS NULL AND target IS NULL\n    ELSE jsonb_typeof(artifact) = 'object'::text AND artifact <> '{}'::jsonb AND jsonb_typeof(target) = 'object'::text AND target <> '{}'::jsonb\nEND IS TRUE", name: "finding_attempts_artifact"
    t.check_constraint "\nCASE\n    WHEN status::text = ANY (ARRAY['grading'::character varying, 'grading_failed'::character varying, 'completed'::character varying]::text[]) THEN answer::text ~ '[^[:space:]]'::text\n    ELSE answer IS NULL\nEND IS TRUE", name: "finding_attempts_answer"
    t.check_constraint "status::text = ANY (ARRAY['generating'::character varying, 'generation_failed'::character varying, 'ready'::character varying, 'grading'::character varying, 'grading_failed'::character varying, 'completed'::character varying]::text[])", name: "finding_attempts_status"
  end

  create_table "finding_practices", force: :cascade do |t|
    t.bigint "source_response_id", null: false
    t.string "section_key", null: false
    t.integer "essential_index", null: false
    t.string "finding_key", limit: 64, null: false
    t.string "concept", null: false
    t.string "bucket", null: false
    t.integer "criterion_version", null: false
    t.string "criterion", limit: 240, null: false
    t.string "finding_text", limit: 400, null: false
    t.string "artifact_quote", limit: 240, null: false
    t.string "answer_quote", limit: 240, null: false
    t.string "status", null: false
    t.datetime "scheduled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["source_response_id", "section_key"], name: "index_finding_practices_on_source", unique: true
    t.check_constraint "essential_index >= 0 AND criterion_version > 0", name: "finding_practices_identity"
    t.check_constraint "status::text <> 'scheduled'::text OR scheduled_at IS NOT NULL", name: "finding_practices_scheduled_at"
    t.check_constraint "status::text = ANY (ARRAY['available'::character varying, 'scheduled'::character varying, 'deferred'::character varying, 'dismissed'::character varying, 'cancelled'::character varying, 'resolved'::character varying]::text[])", name: "finding_practices_status"
  end

  create_table "judge_solves", force: :cascade do |t|
    t.bigint "user_id"
    t.bigint "daily_exercise_id"
    t.datetime "set_generated_at"
    t.string "source", null: false
    t.string "section", null: false
    t.integer "attempt", null: false
    t.boolean "edit_check", null: false
    t.boolean "shipped", null: false
    t.string "never_shown_reason"
    t.boolean "edit_reverted", null: false
    t.string "revert_reason"
    t.string "rung", null: false
    t.boolean "locked", null: false
    t.string "concept"
    t.string "judge_status"
    t.string "judge_pick"
    t.string "key_better", null: false
    t.boolean "matched"
    t.string "unsolved_reason"
    t.string "unsolved_detail"
    t.jsonb "judged_section", null: false
    t.string "section_digest", null: false
    t.string "judge_provider", null: false
    t.string "judge_model", null: false
    t.string "draft_model"
    t.string "app_revision"
    t.string "human_call"
    t.text "human_note"
    t.datetime "human_called_at"
    t.datetime "created_at", null: false
    t.index ["daily_exercise_id", "section", "section_digest"], name: "idx_on_daily_exercise_id_section_section_digest_badb8b5c25"
    t.index ["edit_reverted", "created_at"], name: "index_judge_solves_on_edit_reverted_and_created_at"
    t.index ["source", "matched", "created_at"], name: "index_judge_solves_on_source_and_matched_and_created_at"
    t.index ["user_id"], name: "index_judge_solves_on_user_id"
    t.check_constraint "edit_reverted = (revert_reason IS NOT NULL)", name: "judge_solves_revert_reason_iff_reverted"
    t.check_constraint "matched IS NULL AND human_call IS NULL OR matched IS TRUE AND (human_call IS NULL OR (human_call::text = ANY (ARRAY['key_right'::character varying, 'both_wrong'::character varying, 'both_defensible'::character varying]::text[]))) OR matched IS FALSE AND (human_call IS NULL OR (human_call::text = ANY (ARRAY['key_right'::character varying, 'judge_right'::character varying, 'both_defensible'::character varying]::text[])))", name: "judge_solves_human_call_by_matched"
    t.check_constraint "never_shown_reason IS NULL OR (never_shown_reason::text = ANY (ARRAY['replaced_by_retry'::character varying, 'section_dropped'::character varying]::text[])) AND shipped = false AND source::text = 'live'::text", name: "judge_solves_never_shown_reason"
    t.check_constraint "source::text = 'synthetic'::text OR user_id IS NOT NULL AND daily_exercise_id IS NOT NULL AND set_generated_at IS NOT NULL", name: "judge_solves_owner_unless_synthetic"
    t.check_constraint "source::text = ANY (ARRAY['live'::character varying, 'replay'::character varying, 'synthetic'::character varying]::text[])", name: "judge_solves_source"
  end

  create_table "learner_items", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "concept", null: false
    t.string "bucket", null: false
    t.string "kind", null: false
    t.string "label", null: false
    t.string "term"
    t.jsonb "evidence", default: [], null: false
    t.jsonb "came_up_on", default: [], null: false
    t.string "status", default: "open", null: false
    t.date "expires_on", null: false
    t.date "used_on"
    t.date "closed_on"
    t.date "returned_after"
    t.datetime "reopened_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "user_id, bucket, concept, kind, lower((COALESCE(term, ''::character varying))::text)", name: "index_learner_items_one_open_per_key", unique: true, where: "((status)::text = 'open'::text)"
    t.index ["user_id", "status"], name: "index_learner_items_on_user_id_and_status"
    t.index ["user_id"], name: "index_learner_items_on_user_id"
    t.check_constraint "(kind::text = 'term'::text) = (term IS NOT NULL)", name: "learner_items_term_only_on_terms"
    t.check_constraint "kind::text = ANY (ARRAY['term'::character varying, 'misconception'::character varying, 'concept'::character varying]::text[])", name: "learner_items_kind"
    t.check_constraint "status::text = ANY (ARRAY['open'::character varying, 'used'::character varying, 'dismissed'::character varying, 'expired'::character varying]::text[])", name: "learner_items_status"
  end

  create_table "learner_notes", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "daily_exercise_id", null: false
    t.text "body"
    t.string "question_key"
    t.string "explain_section"
    t.string "explain_concept"
    t.string "explain_phrasing"
    t.text "explanation"
    t.jsonb "explanation_reply"
    t.integer "reply_attempts", default: 0, null: false
    t.datetime "reply_requested_at"
    t.integer "extract_attempts", default: 0, null: false
    t.datetime "extracted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["daily_exercise_id"], name: "index_learner_notes_on_daily_exercise_id", unique: true
    t.index ["user_id"], name: "index_learner_notes_on_user_id"
    t.check_constraint "extract_attempts >= 0 AND extract_attempts <= 2", name: "learner_notes_extract_attempts_range"
    t.check_constraint "reply_attempts >= 0 AND reply_attempts <= 2", name: "learner_notes_reply_attempts_range"
  end

  create_table "level_suggestion_events", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "kind", null: false
    t.string "action", null: false
    t.string "source"
    t.string "from_level"
    t.string "to_level"
    t.integer "window_size", default: 0, null: false
    t.integer "favourable", default: 0, null: false
    t.integer "too_hard_latest3", default: 0, null: false
    t.date "newest_result_on"
    t.datetime "created_at", null: false
    t.index ["user_id"], name: "index_level_suggestion_events_on_user_id"
  end

  create_table "provider_model_catalogs", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "provider", null: false
    t.uuid "credential_revision", null: false
    t.jsonb "entries"
    t.datetime "last_success_at"
    t.datetime "last_attempt_at"
    t.uuid "refresh_claim"
    t.string "refresh_status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "provider"], name: "index_provider_model_catalogs_on_user_id_and_provider", unique: true
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.string "auth_key", null: false
    t.datetime "created_at", null: false
    t.string "endpoint", null: false
    t.datetime "last_delivered_at"
    t.string "p256dh_key", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["user_id"], name: "index_push_subscriptions_on_user_id"
  end

  create_table "recognition_guides", force: :cascade do |t|
    t.string "group_key", null: false
    t.text "questions", null: false
    t.text "contrast", null: false
    t.text "misfires", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id", "group_key"], name: "index_recognition_guides_on_user_id_and_group_key", unique: true
  end

  create_table "review_follow_ups", force: :cascade do |t|
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.bigint "daily_response_id", null: false
    t.integer "role", null: false
    t.string "section", null: false
    t.datetime "updated_at", null: false
    t.index ["daily_response_id", "section", "created_at"], name: "index_review_follow_ups_on_response_section_created"
    t.index ["daily_response_id"], name: "index_review_follow_ups_on_daily_response_id"
  end

  create_table "review_objections", force: :cascade do |t|
    t.bigint "daily_response_id", null: false
    t.string "section_key", null: false
    t.integer "missed_index", null: false
    t.string "graded_rating", null: false
    t.text "graded_claim", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.index ["daily_response_id", "section_key", "missed_index"], name: "index_review_objections_on_claim"
    t.check_constraint "body ~ '[^[:space:]]'::text AND char_length(body) <= 1000", name: "review_objections_body"
    t.check_constraint "graded_claim ~ '[^[:space:]]'::text", name: "review_objections_graded_claim"
    t.check_constraint "graded_rating::text = ANY (ARRAY['beginner'::character varying, 'developing'::character varying, 'solid'::character varying, 'strong'::character varying]::text[])", name: "review_objections_graded_rating"
    t.check_constraint "missed_index >= 0", name: "review_objections_missed_index"
    t.check_constraint "section_key::text ~ '[^[:space:]]'::text", name: "review_objections_section"
  end

  create_table "section_rating_revisions", force: :cascade do |t|
    t.bigint "daily_response_id", null: false
    t.string "section_key", null: false
    t.string "rating", null: false
    t.datetime "created_at", null: false
    t.index ["daily_response_id", "section_key", "created_at", "id"], name: "index_section_rating_revisions_on_history"
    t.check_constraint "rating::text = ANY (ARRAY['too_easy'::character varying, 'right_level'::character varying, 'too_hard'::character varying]::text[])", name: "section_rating_revisions_rating"
    t.check_constraint "section_key::text ~ '[^[:space:]]'::text", name: "section_rating_revisions_section"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.integer "byte_size", null: false
    t.datetime "created_at", null: false
    t.binary "key", null: false
    t.bigint "key_hash", null: false
    t.binary "value", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name", null: false
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "suggested_concepts", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "display_name", null: false
    t.datetime "first_seen_at", null: false
    t.string "language", null: false
    t.datetime "last_seen_at", null: false
    t.string "normalized_name", null: false
    t.integer "occurrences", default: 1, null: false
    t.datetime "reviewed_at"
    t.bigint "reviewed_by_id"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["language", "normalized_name"], name: "index_suggested_concepts_on_language_and_normalized_name", unique: true
    t.index ["reviewed_by_id"], name: "index_suggested_concepts_on_reviewed_by_id"
    t.index ["status"], name: "index_suggested_concepts_on_status"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "anonymized_at"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.jsonb "excluded_section_kinds", default: [], null: false
    t.jsonb "focus_areas", default: [], null: false
    t.string "language", default: "ruby_rails", null: false
    t.string "last_generation_error"
    t.date "last_generation_error_date"
    t.jsonb "locked_section_kinds", default: [], null: false
    t.integer "login_code_attempts", default: 0, null: false
    t.string "login_code_digest"
    t.datetime "login_code_sent_at"
    t.datetime "paused_generation_at"
    t.string "provider"
    t.boolean "push_reminders_enabled", default: false, null: false
    t.integer "reminder_level", default: 0, null: false
    t.jsonb "section_kind_levels", default: {}, null: false
    t.integer "section_kind_preferences_version", default: 0, null: false
    t.jsonb "section_kind_weights", default: {}, null: false
    t.string "skill_level", default: "junior", null: false
    t.string "time_zone"
    t.datetime "updated_at", null: false
    t.jsonb "display_preferences", default: {}, null: false
    t.integer "daily_section_count"
    t.text "api_keys"
    t.string "last_generation_failure"
    t.string "last_generation_failure_provider"
    t.datetime "last_generation_failed_at"
    t.integer "last_generation_retry_after"
    t.boolean "level_suggestions", default: true, null: false
    t.jsonb "level_suggestion_cutoffs", default: {}, null: false
    t.integer "level_suggestion_answers", default: 0, null: false
    t.datetime "track_chosen_at"
    t.jsonb "daily_section_kinds", default: [], null: false
    t.string "otp_secret"
    t.integer "consumed_timestep"
    t.string "otp_backup_codes", array: true
    t.datetime "two_factor_enabled_at"
    t.datetime "second_factor_challenge_at"
    t.integer "second_factor_challenge_failures", default: 0, null: false
    t.integer "second_factor_failures", default: 0, null: false
    t.datetime "second_factor_failures_since"
    t.datetime "sessions_valid_after"
    t.datetime "generating_since"
    t.string "generation_pause_source"
    t.integer "generation_account_failures", default: 0, null: false
    t.jsonb "key_saved_times", default: {}, null: false
    t.boolean "learner_notes_enabled", default: false, null: false
    t.jsonb "ai_model_preferences"
    t.jsonb "provider_credential_revisions"
    t.jsonb "generation_failure_route"
    t.bigint "training_focus_revision", default: 0, null: false
    t.jsonb "section_kind_variants", default: {}, null: false
    t.jsonb "section_kind_support_modes", default: {}, null: false
    t.index ["email"], name: "index_users_on_email", unique: true
  end

  add_foreign_key "api_usages", "users"
  add_foreign_key "concept_masteries", "users"
  add_foreign_key "concept_references", "users"
  add_foreign_key "daily_exercises", "users"
  add_foreign_key "daily_kind_swaps", "users"
  add_foreign_key "daily_recalls", "daily_exercises"
  add_foreign_key "daily_recalls", "users"
  add_foreign_key "daily_responses", "daily_exercises"
  add_foreign_key "daily_responses", "users"
  add_foreign_key "duck_threads", "daily_exercises"
  add_foreign_key "duck_threads", "users"
  add_foreign_key "exercise_additions", "daily_exercises"
  add_foreign_key "featured_concepts", "users"
  add_foreign_key "finding_practice_attempts", "finding_practices", on_delete: :cascade
  add_foreign_key "finding_practices", "daily_responses", column: "source_response_id"
  add_foreign_key "judge_solves", "daily_exercises"
  add_foreign_key "judge_solves", "users"
  add_foreign_key "learner_items", "users"
  add_foreign_key "learner_notes", "daily_exercises"
  add_foreign_key "learner_notes", "users"
  add_foreign_key "level_suggestion_events", "users"
  add_foreign_key "provider_model_catalogs", "users", on_delete: :cascade
  add_foreign_key "push_subscriptions", "users"
  add_foreign_key "recognition_guides", "users"
  add_foreign_key "review_follow_ups", "daily_responses"
  add_foreign_key "review_objections", "daily_responses", on_delete: :cascade
  add_foreign_key "section_rating_revisions", "daily_responses", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
end
