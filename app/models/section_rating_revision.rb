# Design notes: docs/code-notes/app/models/section_rating_revision.md
class SectionRatingRevision < ApplicationRecord
  belongs_to :daily_response

  scope :latest_per_section, -> {
    select("DISTINCT ON (daily_response_id, section_key) section_rating_revisions.*")
      .order(:daily_response_id, :section_key, created_at: :desc, id: :desc)
  }

  def self.revise(user:, response_id:, section:, rating:, expected_revision_id:)
    transaction do
      owner = User.active.lock.find_by(id: user.id)
      response = owner&.daily_responses&.lock&.find_by(id: response_id)
      next :not_found unless response
      next :invalid unless DailyResponse::SELF_RATINGS.include?(rating) && response.rating_revisable?(section)
      next :invalid unless /\A(?:0|[1-9][0-9]*)\z/.match?(expected_revision_id.to_s)

      latest = response.latest_rating_revision_for(section)
      next :unchanged if (latest&.rating || response.self_rating_for(section)) == rating
      next :stale unless expected_revision_id.to_s == (latest&.id || 0).to_s

      create!(daily_response: response, section_key: section, rating: rating, created_at: [ Time.current, latest&.created_at ].compact.max)
      :saved
    end
  end
end
