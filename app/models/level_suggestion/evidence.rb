class LevelSuggestion
  class Evidence
    attr_reader :results, :newest_date

    def self.for(user, today: nil)
      Time.use_zone(user.effective_time_zone) do
        today ||= Date.current
        contested = {}
        results = AdaptationHistory.each(user, on_or_after: today - LevelSuggestion::EVIDENCE_DAYS + 1,
          before: today + 1, require_rubric: true, with_objections: true).flat_map do |response|
          ReviewedSectionResults.for(response, require_rubric: true).map do |result|
            contested[[ result.date, result.kind ]] = ReviewObjection.contested_indexes(response, result.kind).any?
            result
          end
        end
        new(results, contested: contested)
      end
    end

    def initialize(results, contested: {})
      @newest_date = results.map(&:date).max
      @results = results.group_by(&:kind).transform_values do |entries|
        entries.sort_by(&:date).reverse.uniq(&:date).map do |result|
          track_result(result, contested: contested.fetch([ result.date, result.kind ], false))
        end
      end
    end

    private

    def track_result(result, contested:)
      Result.new(date: result.date, level: result.level, ai_rating: result.ai_rating, self_rating: result.self_rating,
        concept: result.concept, bucket: result.bucket, contested: contested)
    end
  end
end
