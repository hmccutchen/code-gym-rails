class DailyRecall < ApplicationRecord
  STATUSES = %w[offered answered uncertain skipped invalidated].freeze
  COMPLETIONS = %w[answered uncertain skipped].freeze

  belongs_to :user
  belongs_to :daily_exercise

  attr_readonly :user_id, :date, :question_id, :question_version, :daily_exercise_id, :draft_scope, :manifest_revision, :selected_at, :exposed_at

  validates :date, :question_id, :selected_at, :exposed_at, presence: true
  validates :question_version, :manifest_revision, numericality: { only_integer: true, greater_than: 0 }
  validates :status, inclusion: { in: STATUSES }
  validates :result, inclusion: { in: %w[correct incorrect] }, allow_nil: true
  validates :draft_scope, format: { with: DailyExercise::DRAFT_SCOPE_FORMAT }
  validate :outcome_matches_status
  validate :exercise_belongs_to_user

  def offered? = status == "offered"

  def finish!(status:, question: nil, choice_id: nil)
    return unless offered?

    update!(status: status, selected_choice: status == "answered" ? choice_id : nil,
      result: status == "answered" ? (question.correct?(choice_id) ? "correct" : "incorrect") : nil,
      completed_at: Time.current)
  end

  private

  def outcome_matches_status
    valid = if offered?
      completed_at.nil? && selected_choice.nil? && result.nil?
    elsif status == "answered"
      completed_at.present? && selected_choice.present? && result.present?
    else
      completed_at.present? && selected_choice.nil? && result.nil?
    end
    errors.add(:status, "does not match its outcome") unless valid
  end

  def exercise_belongs_to_user
    errors.add(:daily_exercise, "must belong to the learner") if daily_exercise && daily_exercise.user_id != user_id
  end
end
