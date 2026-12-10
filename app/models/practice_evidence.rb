class PracticeEvidence
  GAP_LIMIT = 300
  FIRST_BATCH_SIZE = 10

  def self.for(user, before:, kinds: ExerciseSection.keys, initial_ready: false)
    required = PracticeSchedule::Turns::INITIAL_REVIEWED_SETS
    found = { reviewed: initial_ready ? required : 0, struggle: {}, last: nil }
    loop do
      remaining = kinds - found[:struggle].keys
      break if found[:reviewed] >= required && remaining.empty?
      break unless read_until_narrower(user, before, kinds, found)
    end
    { initial_reviewed_sets: found[:reviewed], struggle: found[:struggle], pending: pending_for(user) }
  end

  def self.read_until_narrower(user, before, kinds, found)
    required = PracticeSchedule::Turns::INITIAL_REVIEWED_SETS
    ready = found[:reviewed] >= required
    remaining = kinds - found[:struggle].keys
    size = found[:last] ? AdaptationHistory::BATCH_SIZE : FIRST_BATCH_SIZE
    page = AdaptationHistory.page(user, size: size, before: before, older_than: found[:last], graded_in: (remaining if ready))
    page.responses.each do |response|
      found[:last] = response
      found[:reviewed] += 1 if !ready && response.completion_evidence?(sections: response.adaptation_section_keys)
      (response.assessed_adaptation_sections & remaining).each do |key|
        next if found[:struggle].key?(key)

        value = informative(response, key)
        found[:struggle][key] = value unless value.nil?
      end
      return true if found[:reviewed] >= required && (!ready || (kinds - found[:struggle].keys) != remaining)
    end
    found[:last] = page.last
    page.full
  end
  private_class_method :read_until_narrower

  def self.pending_for(user)
    requests = user.concept_masteries.in_buckets(ConceptBucket.slice_for(user.language))
      .where.not(tier: :paused).where.not(practice_requests: {}).flat_map do |row|
        ConceptMastery::Reconciliation.validate_requests!(row.practice_requests).map do |kind, request|
          { kind: kind, concept: row.concept, bucket: row.language, mode: request.fetch("mode"),
            source_response_id: request.fetch("source_response_id"), requested_at: request.fetch("requested_at") }
        end
      end
    sources = user.daily_responses.where(id: requests.map { |request| request[:source_response_id] })
      .preload(:daily_exercise, :review_objections).index_by(&:id)
    requests.map { |request| request.merge(gap: gap_for(sources[request[:source_response_id]], request)) }
  end

  def self.informative(response, key)
    rating = response.planned_self_rating_for(key)
    return true if !response.ai_rating_favorable?(key) || rating == "too_hard"
    false if DailyResponse::SELF_RATING_FAVORABLE.include?(rating) && !SectionDemand.reduced?(response.daily_exercise.problem_set[key])
  end
  private_class_method :informative

  def self.gap_for(response, request)
    key = request.fetch(:kind)
    return unless response && response.assessed_adaptation_sections.include?(key) &&
      response.mastery_tag(key) == request.values_at(:bucket, :concept)

    points = ReviewProseVerdict.original_missed_slots(response.ai_review[key]).to_a.map { |point| UserText.normalize(point).strip }
    # The prompt gets only prose, so another slot with the same wording would repeat the disputed claim.
    disputed = points.values_at(*ReviewObjection.contested_indexes(response, key))
    points.find { |point| point.present? && !disputed.include?(point) }&.first(GAP_LIMIT)
  end
  private_class_method :gap_for
end
