# Design notes: docs/code-notes/app/models/review_objection.md
class ReviewObjection < ApplicationRecord
  belongs_to :daily_response

  Claim = Data.define(:index, :text, :rating, :token)

  def self.claims_for(response, section)
    return [] unless response.graded_section?(section)

    review = response.ai_review.fetch(section)
    rating = review.fetch(DailyResponse::AI_RATING_FIELD)
    original_slots(review).each_with_index.filter_map do |text, index|
      next if text.blank?

      identity = [ response.id, section, index, rating, text ]
      Claim.new(index:, text:, rating:, token: Digest::SHA256.hexdigest(identity.to_json))
    end
  end

  def self.record(user:, response_id:, section:, claim_token:, body:)
    transaction do
      owner = User.active.lock.find_by(id: user.id)
      response = owner&.daily_responses&.lock&.find_by(id: response_id)
      next :not_found unless response

      claim = claims_for(response, section).find { |candidate| candidate.token == claim_token }
      next :stale unless claim

      explanation = UserText.normalize(body).strip if body.is_a?(String)
      next :invalid if explanation.blank? || explanation.length > UserText::MAX_QUESTION_LENGTH

      objection = response.review_objections.find_or_initialize_by(section_key: section, missed_index: claim.index,
        graded_claim: claim.text, graded_rating: claim.rating, body: explanation)
      next :unchanged if objection.persisted?

      objection.save!
      :saved
    end
  end

  def self.contested_indexes(response, section)
    identities = response.review_objections.pluck(:section_key, :missed_index, :graded_rating, :graded_claim).to_set
    return [] if identities.empty?

    claims_for(response, section).filter_map do |claim|
      claim.index if identities.include?([ section, claim.index, claim.rating, claim.text ])
    end
  end

  def self.original_slots(review)
    return [] unless review.is_a?(Hash)

    audit_key = ReviewProseVerdict::ORIGINAL_KEY
    original = review.fetch(audit_key, review)
    return [] unless original.is_a?(Hash)
    if review.key?(audit_key)
      allowed_fields = ReviewProseVerdict.prose_fields + [ EssentialReviewEntry::ESSENTIAL_GAPS ]
      return [] unless (original.keys - allowed_fields).empty?
    end

    value = original["missed"]
    return [ value ] if value.is_a?(String)
    return value if value.is_a?(Array) && value.all?(String)

    []
  end
end
