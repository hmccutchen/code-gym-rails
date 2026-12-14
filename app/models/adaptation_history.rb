module AdaptationHistory
  BATCH_SIZE = 100
  ORDER = { date: :desc, id: :desc }.freeze

  Page = Data.define(:responses, :last, :full)

  def self.recent(user, limit:, before: nil, require_rubric: false)
    return [] unless limit.positive?

    retained = []
    each(user, before: before, require_rubric: require_rubric, with_revisions: true) do |response|
      projection = yield response
      retained << projection if projection.present?
      break if retained.size >= limit
    end
    retained
  end

  def self.each(user, before: nil, on_or_after: nil, require_rubric: false, graded_in: nil, older_than: nil, with_revisions: false, with_objections: false)
    return enum_for(__method__, user, before: before, on_or_after: on_or_after, require_rubric: require_rubric,
      graded_in: graded_in, older_than: older_than, with_revisions: with_revisions, with_objections: with_objections) unless block_given?

    reviewed(user, before:, on_or_after:, require_rubric:, graded_in:, older_than:, with_revisions:)
      .then { |rows| with_objections ? rows.preload(:review_objections) : rows }
      .find_each(cursor: ORDER.keys, order: ORDER.values, batch_size: BATCH_SIZE) do |response|
        yield response if assessed?(response)
      end
  end

  def self.page(user, size:, before: nil, graded_in: nil, older_than: nil)
    rows = reviewed(user, before:, graded_in:, older_than:, with_revisions: true).order(ORDER).limit(size).to_a
    Page.new(responses: rows.select { |response| assessed?(response) }, last: rows.last, full: rows.size == size)
  end

  def self.reviewed(user, before:, graded_in:, older_than:, with_revisions:, on_or_after: nil, require_rubric: false)
    responses = user.daily_responses.submitted.reviewed.preload(:daily_exercise)
    responses = responses.preload(:latest_section_rating_revisions) if with_revisions
    responses = responses.where("daily_responses.date < ?", before) if before
    responses = responses.where("daily_responses.date >= ?", on_or_after) if on_or_after
    responses = responses.where("(daily_responses.date, daily_responses.id) < (?, ?)", older_than.date, older_than.id) if older_than
    responses = ReviewedSectionResults.with_current_rubric(responses) if require_rubric
    responses = responses.rated_in(graded_in) if graded_in
    responses
  end
  private_class_method :reviewed

  def self.assessed?(response)
    response.assessed_sections.any?
  end
  private_class_method :assessed?
end
