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

    displayed = missed_slots(review["missed"])
    return unless displayed && positions_beside_original?(review)

    entry = essential_entry(ReviewProseVerdict.as_graded(review))
    return unless entry && displayed.count { |slot| slot.strip == entry.text } == 1

    entry
  end

  def self.positions_beside_original?(review)
    audit_key = ReviewProseVerdict::ORIGINAL_KEY
    return review.key?(ESSENTIAL_GAPS) unless review.key?(audit_key)

    original = review[audit_key]
    allowed_fields = ReviewProseVerdict.prose_fields + [ ESSENTIAL_GAPS ]
    return false unless original.is_a?(Hash) && original.key?("missed") && (original.keys - allowed_fields).empty?

    if original["missed"] == review["missed"]
      review.key?(ESSENTIAL_GAPS) && !original.key?(ESSENTIAL_GAPS)
    else
      original.key?(ESSENTIAL_GAPS) && !review.key?(ESSENTIAL_GAPS)
    end
  end
  private_class_method :positions_beside_original?

  def self.essential_entry(review)
    slots = missed_slots(review["missed"])
    return unless slots

    check = RubricCheck.new(review)
    return unless check.agrees? && check.essential_gaps.one?

    index = check.essential_gaps.first
    text = slots.fetch(index).strip
    new(index: index, text: String.new(text)) if text.present?
  end
  private_class_method :essential_entry

  def self.missed_slots(value)
    return [ value ] if value.is_a?(String)

    value if value.is_a?(Array) && value.all?(String)
  end
  private_class_method :missed_slots
end
