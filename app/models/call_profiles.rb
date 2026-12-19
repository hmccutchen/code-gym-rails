# Design notes: docs/code-notes/app/models/call_profiles.md
module CallProfiles
  OPEN_TIMEOUT = 10
  READ_TIMEOUT = 45

  KEY_CHECK_OPEN_TIMEOUT = 3
  KEY_CHECK_READ_TIMEOUT = 5
  KEY_CHECK_TOTAL_SECONDS = KEY_CHECK_OPEN_TIMEOUT + KEY_CHECK_READ_TIMEOUT

  GENERATION_READ_TIMEOUT      = 300
  SHORT_GENERATION_READ_TIMEOUT = 90
  RETRY_READ_TIMEOUT            = SHORT_GENERATION_READ_TIMEOUT

  CONCEPT_REFERENCE_READ_TIMEOUT = SHORT_GENERATION_READ_TIMEOUT

  REVIEW_READ_TIMEOUT = 120

  REVIEW_JUDGE_READ_TIMEOUT = 30

  RETRY_MAX          = 2
  RETRY_MAX_INTERVAL = 8

  DUCK_RESPONSE_MAX_TOKENS = 400

  CONCEPT_ALTERNATE_MAX_TOKENS = 1_500

  PSEUDOCODE_CRITIQUE_JSON_OVERHEAD_TOKENS = 100
  PSEUDOCODE_CRITIQUE_MAX_TOKENS =
    (ExerciseSection::PseudocodeToCode::MAX_CRITIQUE_POINTS *
      ExerciseSection::PseudocodeToCode::MAX_CRITIQUE_POINT_LENGTH / 3) +
    PSEUDOCODE_CRITIQUE_JSON_OVERHEAD_TOKENS

  PROSE_CHARS_PER_TOKEN = 2.5

  DIFFICULTY_ASSESSMENT_JSON_OVERHEAD_TOKENS = 150
  DIFFICULTY_ASSESSMENT_CHARS_PER_TOKEN = PROSE_CHARS_PER_TOKEN
  DIFFICULTY_ASSESSMENT_OVERRUN_HEADROOM = 2
  DIFFICULTY_ASSESSMENT_MAX_TOKENS =
    ((ExerciseSection::MAX_SECTIONS *
      (DailyResponse::MAX_DIFFICULTY_REASON_LENGTH / DIFFICULTY_ASSESSMENT_CHARS_PER_TOKEN) *
      DIFFICULTY_ASSESSMENT_OVERRUN_HEADROOM) +
      DIFFICULTY_ASSESSMENT_JSON_OVERHEAD_TOKENS).ceil

  LEARNER_ITEMS_JSON_OVERHEAD_TOKENS = 50
  LEARNER_ITEMS_MAX_TOKENS = ((LearnerItemsReply::MAX_REPLY_CHARS / PROSE_CHARS_PER_TOKEN) + LEARNER_ITEMS_JSON_OVERHEAD_TOKENS).ceil

  EXPLANATION_REPLY_MAX_TOKENS = 250

  RECALL_QUESTION_JSON_OVERHEAD_TOKENS = 100
  RECALL_QUESTION_OVERRUN_HEADROOM = 2
  RECALL_QUESTION_MAX_TOKENS =
    (((RecallGeneratedQuestion::STEM_LIMIT + (RecallGeneratedQuestion::CHOICE_IDS.size * RecallGeneratedQuestion::CHOICE_LIMIT) +
       RecallGeneratedQuestion::EXPLANATION_LIMIT) / PROSE_CHARS_PER_TOKEN * RECALL_QUESTION_OVERRUN_HEADROOM) +
      RECALL_QUESTION_JSON_OVERHEAD_TOKENS).ceil

  RECALL_JUDGE_MAX_TOKENS = 200

  JUDGE_MEASURED_MAX_OUTPUT_TOKENS = 654

  JUDGE_MAX_TOKENS = 2_000

  REVIEW_JUDGE_MEASURED_MAX_OUTPUT_TOKENS = 371

  REVIEW_JUDGE_MAX_TOKENS = 1_500

  BY_PURPOSE = {
    "generate_exercise"           => { responsibility: :generation, read_timeout: GENERATION_READ_TIMEOUT },
    "retry_section"               => { responsibility: :generation, read_timeout: RETRY_READ_TIMEOUT },
    "review_response"             => { responsibility: :grading, cache_system: true, read_timeout: REVIEW_READ_TIMEOUT },
    "assess_difficulty"           => { responsibility: :grading, max_tokens: DIFFICULTY_ASSESSMENT_MAX_TOKENS },
    "generate_concept_reference"  => { responsibility: :assistance, read_timeout: CONCEPT_REFERENCE_READ_TIMEOUT },
    "generate_concept_ladder"     => { responsibility: :assistance, read_timeout: CONCEPT_REFERENCE_READ_TIMEOUT },
    "generate_recognition_guide"  => { responsibility: :assistance, read_timeout: CONCEPT_REFERENCE_READ_TIMEOUT },
    "explain_concept_differently" => { responsibility: :assistance, max_tokens: CONCEPT_ALTERNATE_MAX_TOKENS },
    "explain_differently"         => { responsibility: :assistance },
    "review_follow_up"            => { responsibility: :assistance },
    "duck_thread"                 => { responsibility: :assistance, max_tokens: DUCK_RESPONSE_MAX_TOKENS, cache_system: true, allow_truncated: true },
    "pseudocode_critique"         => { responsibility: :assistance, max_tokens: PSEUDOCODE_CRITIQUE_MAX_TOKENS },
    "pseudocode_translate"        => { responsibility: :grading },
    "judge_section"               => { responsibility: :judging, response_schema: true, max_tokens: JUDGE_MAX_TOKENS },
    "judge_review"                => { responsibility: :judging, response_schema: true, max_tokens: REVIEW_JUDGE_MAX_TOKENS, read_timeout: REVIEW_JUDGE_READ_TIMEOUT, single_attempt: true },
    "extract_learner_items"       => { responsibility: :personalization, max_tokens: LEARNER_ITEMS_MAX_TOKENS },
    "explanation_reply"           => { responsibility: :grading, max_tokens: EXPLANATION_REPLY_MAX_TOKENS },
    "generate_recall_question"    => { responsibility: :assistance, max_tokens: RECALL_QUESTION_MAX_TOKENS },
    "judge_recall_question"       => { responsibility: :judging, response_schema: true, max_tokens: RECALL_JUDGE_MAX_TOKENS }
  }.freeze

  def self.fetch(purpose) = BY_PURPOSE.fetch(purpose).except(:responsibility, :response_schema)

  def self.responsibility_for(purpose) = BY_PURPOSE.fetch(purpose).fetch(:responsibility)

  def self.requires_response_schema_for?(purpose) = BY_PURPOSE.fetch(purpose).fetch(:response_schema, false)

  def self.call_budget_seconds(read_timeout)
    (read_timeout * (RETRY_MAX + 1)) + (RETRY_MAX * RETRY_MAX_INTERVAL)
  end

  def self.worst_case_call_seconds(read_timeout)
    call_budget_seconds(read_timeout) + ((RETRY_MAX + 1) * OPEN_TIMEOUT)
  end

  def self.single_attempt_call_seconds(read_timeout)
    OPEN_TIMEOUT + read_timeout
  end

  def self.call_worst_case_seconds(read_timeout:, single_attempt:)
    single_attempt ? single_attempt_call_seconds(read_timeout) : worst_case_call_seconds(read_timeout)
  end

  def self.worst_case_seconds_for(purpose)
    profile = fetch(purpose)
    call_worst_case_seconds(read_timeout: profile.fetch(:read_timeout, READ_TIMEOUT), single_attempt: profile.fetch(:single_attempt, false))
  end

  REFERENCE_CHECK = { single_attempt: true }.freeze
  REFERENCE_CHECK_SECONDS = call_worst_case_seconds(read_timeout: fetch("judge_section").fetch(:read_timeout, READ_TIMEOUT), **REFERENCE_CHECK)

  JUDGED_GENERATION_BUDGET = worst_case_seconds_for("generate_exercise") +
                             worst_case_seconds_for("judge_section") +
                             ([ DailyPlan::DAILY_JUDGE_RETRIES, DailyPlan::ROTATED_JUDGE_RETRIES ].max *
                               (worst_case_seconds_for("retry_section") + worst_case_seconds_for("judge_section"))) +
                             REFERENCE_CHECK_SECONDS +
                             (ExerciseSection.all.any?(&:rejudge_edits?) ? worst_case_seconds_for("judge_section") : 0)
end
