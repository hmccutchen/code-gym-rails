class DailyRecall < ApplicationRecord
  STATIC_STATUSES = %w[offered answered uncertain skipped invalidated].freeze
  PREPARATION_STATUSES = %w[pending running].freeze
  STATUSES = (STATIC_STATUSES + PREPARATION_STATUSES + %w[ready unavailable]).freeze
  COMPLETIONS = %w[answered uncertain skipped].freeze
  IMMUTABLE_AFTER_SET = %i[selected_at exposed_at question_payload].freeze
  PREPARATION_ATTEMPTS = 2
  PREPARATION_BUDGET = (PREPARATION_ATTEMPTS * (CallProfiles.worst_case_seconds_for("generate_recall_question") +
                                                CallProfiles.worst_case_seconds_for("judge_recall_question"))).seconds
  PREPARATION_STALE_AFTER = PREPARATION_BUDGET + DailyExercise::WRITE_MARGIN

  belongs_to :user
  belongs_to :daily_exercise

  self.filter_attributes += %i[question_payload]

  attr_readonly :user_id, :date, :source, :question_id, :question_version, :daily_exercise_id, :draft_scope, :manifest_revision

  validates :source, inclusion: { in: %w[static dynamic] }
  validates :date, presence: true
  validates :question_id, presence: true, unless: :dynamic?
  validate :generated_identity_is_valid, on: :create, if: :dynamic?
  validates :question_version, :manifest_revision, numericality: { only_integer: true, greater_than: 0 }
  validates :status, inclusion: { in: STATUSES }
  validates :result, inclusion: { in: %w[correct incorrect] }, allow_nil: true
  validates :draft_scope, format: { with: DailyExercise::DRAFT_SCOPE_FORMAT }
  validate :outcome_matches_status
  validate :record_matches_status
  validate :question_payload_is_valid, if: :will_save_change_to_question_payload?
  validate :immutable_after_set, on: :update
  validate :exercise_belongs_to_user

  def dynamic? = source == "dynamic"
  def preparing? = PREPARATION_STATUSES.include?(status)
  def ready? = status == "ready"
  def unavailable? = status == "unavailable"
  def offered? = status == "offered"

  def preparation_abandoned?
    status == "running" && selected_at.present? && selected_at < PREPARATION_STALE_AFTER.ago
  end

  def question
    if dynamic?
      RecallGeneratedQuestion.load(id: question_id, version: question_version, payload: question_payload)
    else
      RecallQuestionBank.find(question_id, question_version)
    end
  end

  def snapshot_matches?(exercise)
    exercise&.id == daily_exercise_id && exercise.date == date && exercise.draft_scope == draft_scope &&
      exercise.manifest_revision == manifest_revision
  end

  def offer!
    return unless ready? && question

    update!(status: "offered", exposed_at: Time.current)
  end

  def withdraw!
    return unless preparing? || ready?

    update!(status: "unavailable", completed_at: Time.current)
  end

  def finish!(status:, question: nil, choice_id: nil)
    return unless offered?

    update!(status: status, selected_choice: status == "answered" ? choice_id : nil,
      result: status == "answered" ? (question.correct?(choice_id) ? "correct" : "incorrect") : nil,
      completed_at: Time.current)
  end

  private

  def outcome_matches_status
    completed = !(preparing? || ready? || offered?)
    valid_choice = status == "answered" ? selected_choice.present? && result.present? : selected_choice.nil? && result.nil?
    errors.add(:status, "does not match its outcome") unless valid_choice && completed == completed_at.present?
  end

  def record_matches_status
    valid = if dynamic?
      dynamic_record_matches_status?
    else
      STATIC_STATUSES.include?(status) && selected_at.present? && exposed_at.present? && question_payload.nil?
    end
    errors.add(:status, "does not match its stored question or exposure") unless valid
  end

  def dynamic_record_matches_status?
    if preparing?
      (status != "pending" || selected_at.nil?) && exposed_at.nil? && question_payload.nil?
    elsif unavailable?
      exposed_at.nil? && (question_payload.nil? || selected_at.present?)
    else
      selected_at.present? && !question_payload.nil? && (ready? == exposed_at.nil?)
    end
  end

  def generated_identity_is_valid
    valid = RecallGeneratedQuestion.valid_identity?(id: question_id, version: question_version)
    errors.add(:question_id, "or question version is invalid") unless valid
  end

  def question_payload_is_valid
    errors.add(:question_payload, "is invalid") if !question_payload.nil? && (!dynamic? || !question)
  end

  def immutable_after_set
    IMMUTABLE_AFTER_SET.each do |field|
      errors.add(field, "cannot change once set") if will_save_change_to_attribute?(field) && !attribute_in_database(field).nil?
    end
  end

  def exercise_belongs_to_user
    errors.add(:daily_exercise, "must belong to the learner") if daily_exercise && daily_exercise.user_id != user_id
  end
end
