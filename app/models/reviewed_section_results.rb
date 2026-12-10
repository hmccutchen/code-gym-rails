class ReviewedSectionResults
  RUBRIC_VERSION = 1
  RUBRIC_STAMPED = "jsonb_path_exists(ai_review, '$.*.rubric ? (@ == $version)', jsonb_build_object('version', CAST(:version AS integer)))"
  private_constant :RUBRIC_STAMPED

  # The lowest AI rating a co-favourable result can carry.
  FAVOURABLE_BAR = DailyResponse::AI_RATING_FAVORABLE.min_by { |rating| ConceptMastery::AI_RATING_RANK.fetch(rating) }

  Result = Data.define(:date, :kind, :level, :ai_rating, :self_rating, :eased, :concept, :bucket) do
    def initialize(date:, kind:, level:, ai_rating:, self_rating:, eased: false, concept: nil, bucket: nil)
      super
    end

    def at_or_above?(bar) = ReviewedSectionResults.at_or_above?(ai_rating, bar)
    def favourable?(bar:) = ReviewedSectionResults.favourable?(ai_rating, self_rating, bar: bar)
    def too_hard? = ReviewedSectionResults.too_hard?(self_rating)
  end

  # ConceptMastery and RungLedger predate these rules and still read the rating lists directly.
  def self.at_or_above?(ai_rating, bar)
    rank = ConceptMastery::AI_RATING_RANK[ai_rating]
    rank.present? && rank >= ConceptMastery::AI_RATING_RANK.fetch(bar)
  end

  # The AI rating's calibration is unverified, so the engineer's own rating must agree.
  def self.favourable?(ai_rating, self_rating, bar:)
    at_or_above?(ai_rating, bar) && DailyResponse::SELF_RATING_FAVORABLE.include?(self_rating)
  end

  def self.too_hard?(self_rating) = DailyResponse::SELF_RATING_UNFAVORABLE.include?(self_rating)

  # Registry order, so a rule taking the latest n results cuts a day at the same place every time.
  def self.for(response, require_rubric: false, include_eased: false)
    response.assessed_adaptation_sections.sort_by { |section| ExerciseSection.keys.index(section) }.filter_map do |section|
      data = response.daily_exercise.problem_set[section]
      review = response.ai_review[section]
      next unless counts?(data, review, require_rubric, include_eased)

      bucket, concept = response.mastery_tag(section)
      Result.new(date: response.date, kind: section, level: data["pitched_at"], ai_rating: review["rating"],
                 self_rating: response.self_rating_for(section), eased: SectionDemand.reduced?(data), concept: concept, bucket: bucket)
    end
  end

  def self.current_rubric?(review) = review.is_a?(Hash) && review["rubric"] == RUBRIC_VERSION

  # A coarse prefilter only: malformed, inactive or ungraded sections can still match.
  def self.with_current_rubric(responses) = responses.where(RUBRIC_STAMPED, version: RUBRIC_VERSION)

  def self.counts?(data, review, require_rubric, include_eased)
    (include_eased ? KindDifficulty::LEVELS.include?(data["pitched_at"]) : SectionDemand.normal?(data)) &&
      (!require_rubric || current_rubric?(review))
  end
  private_class_method :counts?
end
