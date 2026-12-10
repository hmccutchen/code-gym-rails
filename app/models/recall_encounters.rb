class RecallEncounters
  LIMIT = 180

  def self.for(user, limit: LIMIT)
    Time.use_zone(user.effective_time_zone) do
      buckets = ConceptBucket.slice_for(user.language)
      prior = user.daily_responses.where("date < ? AND submitted_at < ?", Date.current, Date.current.beginning_of_day)
        .includes(:daily_exercise).order(date: :desc, id: :desc).limit(limit)
      prior.each_with_object({}) do |response, found|
        next unless response.concept_tags.is_a?(Hash) && response.answers.is_a?(Hash) && response.daily_exercise&.problem_set.is_a?(Hash)

        response.answered_concept_tags.each do |kind, concept|
          bucket = ConceptBucket.for(kind, response.daily_exercise.language)
          next unless buckets.include?(bucket) && ConceptBucket.valid_kind_identity?(kind: kind, concept: concept, bucket: bucket)

          identity = [ concept, bucket ]
          found[identity] = [ found[identity], response.date ].compact.min
        end
      end
    end
  end
end
