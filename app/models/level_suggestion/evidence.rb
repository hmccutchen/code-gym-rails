class LevelSuggestion
  class Evidence
    attr_reader :results, :newest_date

    def self.for(user, today: nil)
      Time.use_zone(user.effective_time_zone) do
        today ||= Date.current
        contested = {}
        aids = {}
        demand = {}
        results = AdaptationHistory.each(user, on_or_after: today - LevelSuggestion::EVIDENCE_DAYS + 1,
          before: today + 1, require_rubric: true, with_objections: true).flat_map do |response|
          recorded_aids = response.section_aids_record
          ReviewedSectionResults.for(response, require_rubric: true).map do |result|
            contested[[ result.date, result.kind ]] = ReviewObjection.contested_indexes(response, result.kind).any?
            aids[[ result.date, result.kind ]] = recorded_aids.section(result.kind)
            demand[[ result.date, result.kind ]] = demand_status(response, result)
            result
          end
        end
        new(results, contested: contested, aids: aids, demand: demand)
      end
    end

    def self.demand_status(response, result)
      return unless response.daily_exercise.user_id == response.user_id

      notes = response.daily_exercise.plan_notes
      rungs = notes["kind_rungs"] if notes.is_a?(Hash)
      return unless rungs.is_a?(Hash) && rungs[result.kind] == result.level

      DemandJudgment.verified(DemandJudgment.entries(notes)[result.kind], kind: ExerciseSection.for(result.kind),
        section: response.section_data(result.kind), rung: result.level, notes: notes)&.fetch("status")
    end
    private_class_method :demand_status

    def initialize(results, contested: {}, aids: {}, demand: {})
      @newest_date = results.map(&:date).max
      @results = results.group_by(&:kind).transform_values do |entries|
        entries.sort_by(&:date).reverse.uniq(&:date).map do |result|
          track_result(result, contested: contested.fetch([ result.date, result.kind ], false), aids: aids[[ result.date, result.kind ]], demand_status: demand[[ result.date, result.kind ]])
        end
      end
    end

    private

    def track_result(result, contested:, aids:, demand_status:)
      Result.new(date: result.date, level: result.level, ai_rating: result.ai_rating, self_rating: result.self_rating,
        concept: result.concept, bucket: result.bucket, contested: contested, aids: aids, demand_status: demand_status)
    end
  end
end
