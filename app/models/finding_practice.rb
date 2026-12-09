class FindingPractice < ApplicationRecord
  SOURCE_FIELDS = %i[section_key essential_index finding_key concept bucket criterion_version criterion finding_text artifact_quote answer_quote].freeze
  SCHEDULE_LIMIT = 3
  STATUSES = %w[available scheduled deferred dismissed cancelled resolved].freeze

  belongs_to :source_response, class_name: "DailyResponse", inverse_of: :finding_practices

  has_one :finding_practice_attempt, inverse_of: :finding_practice

  self.filter_attributes += %i[criterion finding_text artifact_quote answer_quote]
  scope :scheduled, -> { where(status: "scheduled") }

  validates :status, inclusion: { in: STATUSES }
  validates :scheduled_at, presence: true, if: -> { status == "scheduled" }
  validates :section_key, uniqueness: { scope: :source_response_id }
  validate :matches_source, on: :create
  validate :preserves_source, on: :update

  def self.state_token(record)
    return "unsaved" if record.nil? || (record.status == "available" && record.scheduled_at.nil?)

    [ record.id, record.status, record.scheduled_at&.utc&.iso8601(6), record.updated_at.utc.iso8601(6) ].join(":")
  end

  def accept_for_practice!
    accepted = Time.current.floor(6)
    accepted = scheduled_at + Rational(1, 1_000_000) if scheduled_at && accepted <= scheduled_at
    update!(status: "scheduled", scheduled_at: accepted)
  end

  def acceptance_identity
    { "practice_id" => id, "scheduled_at" => scheduled_at.utc.iso8601(6) } if scheduled_at
  end

  def graded_source = matching_source(FindingSource.as_graded(source_response, section_key))
  def current_source = matching_source(FindingSource.for(source_response, section_key))

  private

  def matches_source
    stored_response = DailyResponse.eager_load(:daily_exercise).find_by(id: source_response_id)
    errors.add(:source_response, "must contain the captured finding") unless matching_source(FindingSource.for(stored_response, section_key))
  end

  def matching_source(source)
    source if source && SOURCE_FIELDS.all? { |field| self[field] == source.public_send(field) }
  end

  def preserves_source
    if will_save_change_to_source_response_id? || SOURCE_FIELDS.any? { |field| will_save_change_to_attribute?(field) }
      errors.add(:source_response, "cannot change the captured finding")
    end
  end
end
