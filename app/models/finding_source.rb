require "digest"

class FindingSource < Data.define(:user_id, :response_id, :section_key, :finding_key, :essential_index, :finding_text,
  :criterion, :criterion_version, :concept, :bucket, :artifact_quote, :answer_quote)
  FIELD = "finding_source".freeze
  FIELDS = %w[answer_quote artifact_quote criterion criterion_version essential_index].freeze
  MAX_FINDING = 400
  MAX_QUOTE = FindingCriterion::MAX_QUOTE

  def self.for(response, section)
    source = as_graded(response, section)
    source unless source&.contested?(response)
  end

  def contested?(response)
    ReviewObjection.contested_indexes(response, section_key).include?(essential_index)
  end

  # Already-delivered work can still be assessed against its frozen criterion.
  def self.as_graded(response, section)
    key = section.to_s
    return unless eligible_section?(response, key) && response.assessed_adaptation_sections.include?(key)

    return if response.review_follow_up_sections.pluck(:section).include?(key)

    entry = EssentialReviewEntry.call(response, key)
    return unless entry && usable_text?(entry.text, MAX_FINDING)

    review = response.ai_review.fetch(key)
    return if review["ungradable"] == true

    data = response.section_data(key)
    answer = response.answer_for(key)
    citation = if review.key?(FIELD)
      verified_citation(review[FIELD], entry, key, data, answer)
    else
      ExerciseSection.for(key).historical_finding_citation(entry: entry, data: data, answer: answer, language: response.daily_exercise.language)
    end
    return unless citation

    bucket, concept = response.mastery_tag(key)
    identity = [ response.user_id, response.id, response.daily_exercise_id, response.date, key, bucket, concept, entry.index,
      entry.text, citation.values_at(*FIELDS), FindingCriterion.digest(data), response.answers.fetch(key) ]
    new(user_id: response.user_id, response_id: response.id, section_key: key, finding_key: Digest::SHA256.hexdigest(JSON.generate(identity)),
      essential_index: entry.index, finding_text: entry.text, criterion: citation.fetch("criterion"), criterion_version: citation.fetch("criterion_version"),
      concept: concept, bucket: bucket, artifact_quote: citation.fetch("artifact_quote"), answer_quote: citation.fetch("answer_quote"))
  end

  def self.eligible_section?(response, key)
    return false unless response&.persisted? && response.submitted? && response.user_id == response.daily_exercise&.user_id
    return false unless DailyExercise::LANGUAGES.include?(response.daily_exercise.language) && response.daily_exercise.problem_set.is_a?(Hash)
    return false unless response.answers.is_a?(Hash) && response.section_keys.include?(key) && response.answered?(key)

    section = response.section_data(key)
    section.is_a?(Hash) && response.mastery_tag(key)&.last == section["concept"] && ExerciseSection.for(key).mastery_evidence?(section) &&
      FindingCriterion.for_kind(key).any? { |criterion| criterion.concept == section["concept"] } &&
      ExerciseSection.for(key).finding_artifact?(section)
  end

  def self.review_with_citation(raw, key:, data:, answer:, requested:)
    review = raw.except(FIELD)
    return review unless requested

    entry = EssentialReviewEntry.from_review(review) if DailyResponse::AI_RATING_UNFAVORABLE.include?(review["rating"])
    citation = verified_citation(raw[FIELD], entry, key, data, answer) if entry && usable_text?(entry.text, MAX_FINDING)
    review.merge(FIELD => citation)
  end

  def self.verified_citation(value, entry, key, data, answer)
    return unless value.is_a?(Hash) && value.keys.sort == FIELDS
    return unless value["essential_index"].eql?(entry.index) && value["criterion_version"].eql?(FindingCriterion::VERSION)

    criterion = FindingCriterion.find(value["criterion"], version: value["criterion_version"])
    return unless criterion && criterion.kind == key && criterion.concept == data["concept"]

    artifact_quote = value["artifact_quote"]
    answer_quote = value["answer_quote"]
    return unless usable_text?(artifact_quote, MAX_QUOTE) && FindingCriterion.anchored?(data, criterion, artifact_quote)
    return unless usable_text?(answer_quote, MAX_QUOTE) && answer_quote.length >= 8 && answer.is_a?(String) &&
      answer.include?(answer_quote) && answer.index(answer_quote) == answer.rindex(answer_quote) && answer_quote != artifact_quote
    return unless entry.text.include?(artifact_quote) && entry.text.include?(answer_quote)

    value.slice(*FIELDS)
  end
  private_class_method :verified_citation

  def self.usable_text?(text, limit)
    text.is_a?(String) && text.present? && text.length <= limit && text == text.strip && UserText.normalize(text) == text
  end
  private_class_method :usable_text?
end
