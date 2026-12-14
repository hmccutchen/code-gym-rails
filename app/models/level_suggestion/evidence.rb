class LevelSuggestion
  class Evidence
    attr_reader :results, :newest_date

    def self.for(user, today: nil)
      Time.use_zone(user.effective_time_zone) do
        today ||= Date.current
        contested = {}
        aids = {}
        results = AdaptationHistory.each(user, on_or_after: today - LevelSuggestion::EVIDENCE_DAYS + 1,
          before: today + 1, require_rubric: true, with_objections: true).flat_map do |response|
          recorded_aids = response.section_aids_record
          ReviewedSectionResults.for(response, require_rubric: true).map do |result|
            contested[[ result.date, result.kind ]] = ReviewObjection.contested_indexes(response, result.kind).any?
            aids[[ result.date, result.kind ]] = recorded_aids.section(result.kind)
            result
          end
        end
        new(results, contested: contested, aids: aids)
      end
    end

    def initialize(results, contested: {}, aids: {})
      @newest_date = results.map(&:date).max
      @results = results.group_by(&:kind).transform_values do |entries|
        entries.sort_by(&:date).reverse.uniq(&:date).map do |result|
          track_result(result, contested: contested.fetch([ result.date, result.kind ], false), aids: aids[[ result.date, result.kind ]])
        end
      end
    end

    private

    def track_result(result, contested:, aids:)
      Result.new(date: result.date, level: result.level, ai_rating: result.ai_rating, self_rating: result.self_rating,
        concept: result.concept, bucket: result.bucket, contested: contested, aids: aids)
    end
  end
end
