module AdaptationHistory
  BATCH_SIZE = 100
  GRADED_IN = "EXISTS (SELECT 1 FROM unnest(ARRAY[:kinds]::text[]) AS kind " \
    "WHERE daily_responses.ai_review -> kind ->> :field IN (:ratings))"
  private_constant :GRADED_IN

  def self.recent(user, limit:, before: nil, require_rubric: false)
    return [] unless limit.positive?

    retained = []
    each(user, before: before, require_rubric: require_rubric) do |response|
      projection = yield response
      retained << projection if projection.present?
      break if retained.size >= limit
    end
    retained
  end

  def self.each(user, before: nil, on_or_after: nil, require_rubric: false, graded_in: nil, older_than: nil, batch_size: BATCH_SIZE)
    return enum_for(__method__, user, before: before, on_or_after: on_or_after, require_rubric: require_rubric,
      graded_in: graded_in, older_than: older_than, batch_size: batch_size) unless block_given?

    responses = user.daily_responses.submitted.reviewed.preload(:daily_exercise)
    responses = responses.where("daily_responses.date < ?", before) if before
    responses = responses.where("daily_responses.date >= ?", on_or_after) if on_or_after
    responses = responses.where("(daily_responses.date, daily_responses.id) < (?, ?)", older_than.date, older_than.id) if older_than
    responses = ReviewedSectionResults.with_current_rubric(responses) if require_rubric
    responses = graded(responses, graded_in) if graded_in
    responses.find_each(cursor: %i[date id], order: %i[desc desc], batch_size: batch_size) do |response|
      next if response.assessed_sections.empty?

      yield response
    end
  end

  # A coarse prefilter only: DailyResponse#assessed_sections still decides which graded kinds count.
  def self.graded(responses, kinds)
    responses.where(GRADED_IN, kinds: kinds, field: DailyResponse::AI_RATING_FIELD, ratings: ConceptMastery::AI_RATING_RANK.keys)
  end
  private_class_method :graded
end
