class EssentialReviewEntry < Data.define(:index, :text)
  ESSENTIAL_GAPS = "essential_gaps"

  def self.call(response, section)
    return unless response.submitted? && response.ai_review.is_a?(Hash)

    kind = ExerciseSection.find(section)
    return if kind.nil? || kind.rating_fixed?

    review = response.ai_review[section.to_s]
    return unless ReviewedSectionResults.current_rubric?(review) && response.ai_rating_unfavorable?(section)

    from_review(review)
  end

  def self.from_review(review)
    return unless review.is_a?(Hash)

    displayed = ReviewProseVerdict.missed_slots(review["missed"])
    original = ReviewProseVerdict.original_missed_slots(review)
    return unless displayed && original && positions_beside_original?(review)

    entry = essential_entry(ReviewProseVerdict.as_graded(review), original)
    return unless entry && displayed.count { |slot| slot.strip == entry.text } == 1

    entry
  end

  def self.positions_beside_original?(review)
    audit_key = ReviewProseVerdict::ORIGINAL_KEY
    return review.key?(ESSENTIAL_GAPS) unless review.key?(audit_key)

    original = review[audit_key]
    if original["missed"] == review["missed"]
      review.key?(ESSENTIAL_GAPS) && !original.key?(ESSENTIAL_GAPS)
    else
      original.key?(ESSENTIAL_GAPS) && !review.key?(ESSENTIAL_GAPS)
    end
  end
  private_class_method :positions_beside_original?

  def self.essential_entry(review, slots)
    check = RubricCheck.new(review)
    return unless check.agrees? && check.essential_gaps.one?

    index = check.essential_gaps.first
    text = slots.fetch(index).strip
    new(index: index, text: String.new(text)) if text.present?
  end
  private_class_method :essential_entry
end
