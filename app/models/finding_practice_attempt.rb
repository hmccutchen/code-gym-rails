class FindingPracticeAttempt < ApplicationRecord
  STATUSES = %w[generating generation_failed ready grading grading_failed completed].freeze
  GENERATION_BUDGET = %w[generate_exercise judge_section retry_section judge_section].sum { |purpose| CallProfiles.worst_case_seconds_for(purpose) }
  GRADE_BUDGET = CallProfiles.worst_case_seconds_for("review_response")
  BUDGETS = { "generating" => GENERATION_BUDGET, "grading" => GRADE_BUDGET }.freeze
  FAILURES = { "generating" => "generation_failed", "grading" => "grading_failed" }.freeze
  MAX_ANSWER_LENGTH = UserText::MAX_ANSWER_LENGTH
  FROZEN_WHEN_SET = %i[artifact target answer result].freeze

  belongs_to :finding_practice, inverse_of: :finding_practice_attempt
  self.filter_attributes += FROZEN_WHEN_SET

  validates :finding_practice_id, uniqueness: true
  validates :language, inclusion: { in: DailyExercise::LANGUAGES }
  validates :status, inclusion: { in: STATUSES }
  validates :answer, length: { maximum: MAX_ANSWER_LENGTH }, allow_nil: true
  validate :matches_phase
  validate :preserves_evidence, on: :update

  def claim_expires_at
    budget = BUDGETS[status]
    claimed_at + budget + DailyExercise::WRITE_MARGIN if budget && claimed_at
  end

  def retryable?
    return true if FAILURES.value?(status)

    expiry = claim_expires_at
    expiry.present? && expiry <= Time.current
  end

  private

  def matches_phase
    generating = %w[generating generation_failed].include?(status)
    answered = %w[grading grading_failed completed].include?(status)
    errors.add(:claimed_at, :invalid) unless claimed_at.present? == %w[generating grading].include?(status)
    errors.add(:artifact, :invalid) unless valid_payload?(artifact, required: !generating)
    errors.add(:target, :invalid) unless valid_payload?(target, required: !generating)
    errors.add(:answer, :invalid) unless answered ? answer.present? : answer.nil?
    errors.add(:result, :invalid) unless valid_payload?(result, required: status == "completed")
  end

  def valid_payload?(value, required:)
    required ? value.is_a?(Hash) && value.present? : value.nil?
  end

  def preserves_evidence
    errors.add(:finding_practice, "cannot change") if will_save_change_to_finding_practice_id?
    errors.add(:language, "cannot change") if will_save_change_to_language?
    FROZEN_WHEN_SET.each do |field|
      errors.add(field, "cannot change once saved") if !attribute_in_database(field).nil? && will_save_change_to_attribute?(field)
    end
  end
end
