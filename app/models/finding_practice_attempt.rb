class FindingPracticeAttempt < ApplicationRecord
  STATUSES = %w[generating generation_failed ready grading grading_failed completed].freeze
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

  def self.recent_addressed_for(user)
    attempts = user.finding_practice_attempts.where(status: "completed").where("result ->> 'outcome' = ?", "addressed")
      .preload(finding_practice: { source_response: %i[daily_exercise review_follow_up_sections review_objections] })
      .order(created_at: :desc, id: :desc).limit(FindingReviewEvidence::RECENT_COUNT)
    attempts.select(&:verified_application?)
  end

  def verified_application?
    source = finding_practice.current_source
    return false unless source && source.bucket == ConceptBucket.for(source.section_key, language)

    binding = FindingTargetGrade.for_artifact(source: source, target: target, data: artifact, answer: answer)
    return false unless binding && result.is_a?(Hash) && result["outcome"] == "addressed"

    binding.verdict(target.slice(*FindingTargetGrade::IDENTITY).merge(result.except("feedback"))).present?
  end

  def claim_expires_at
    budget = case status
    when "generating" then ImmediateFindingPlan.generation_budget
    when "grading" then CallProfiles.worst_case_seconds_for("review_response")
    end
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
