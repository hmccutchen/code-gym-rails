module SelfRatingHelper
  def self_rating_labels
    DailyResponse::SELF_RATINGS.index_with { |rating| t("self_ratings.#{rating}") }
  end

  def submitted_rating_pill(response, section, value)
    revised = response.reviewed? && response.latest_rating_revision_for(section)
    key = revised ? "section_rating_revisions.original_pill" : "history.index.rating"
    t(key, section: section.humanize, rating: self_rating_labels[value])
  end

  def self_rating_label(response, section)
    self_rating_labels[response.self_rating_for(section)]
  end
end
