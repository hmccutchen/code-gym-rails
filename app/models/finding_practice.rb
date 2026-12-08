class FindingPractice < ApplicationRecord
  SOURCE_FIELDS = %i[section_key essential_index finding_key concept bucket criterion_version criterion finding_text artifact_quote answer_quote].freeze
  STATUSES = %w[available scheduled deferred dismissed cancelled resolved].freeze

  belongs_to :source_response, class_name: "DailyResponse", inverse_of: :finding_practices

  self.filter_attributes += %i[criterion finding_text artifact_quote answer_quote]
  scope :scheduled, -> { where(status: "scheduled") }

  validates :status, inclusion: { in: STATUSES }
  validates :scheduled_at, presence: true, if: -> { status == "scheduled" }
  validates :section_key, uniqueness: { scope: :source_response_id }
  validate :matches_source, on: :create
  validate :preserves_source, on: :update

  def current_source = matching_source(source_response)

  private

  def matches_source
    stored_response = DailyResponse.eager_load(:daily_exercise).find_by(id: source_response_id)
    errors.add(:source_response, "must contain the captured finding") unless matching_source(stored_response)
  end

  def matching_source(response)
    source = FindingSource.for(response, section_key)
    source if source && SOURCE_FIELDS.all? { |field| self[field] == source.public_send(field) }
  end

  def preserves_source
    if will_save_change_to_source_response_id? || SOURCE_FIELDS.any? { |field| will_save_change_to_attribute?(field) }
      errors.add(:source_response, "cannot change the captured finding")
    end
  end
end
