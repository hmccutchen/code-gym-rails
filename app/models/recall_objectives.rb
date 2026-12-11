class RecallObjectives
  Objective = Data.define(:concept, :bucket, :purpose, :criterion, :criterion_version, :finding_key) do
    def identity = [ purpose, bucket, concept, criterion_version, criterion ]
  end

  def self.for(user)
    Time.use_zone(user.effective_time_zone) do
      buckets = ConceptBucket.slice_for(user.language)
      retention = user.concepts_due_for_retention_check_in(buckets).map do |mastery|
        Objective.new(concept: mastery.concept, bucket: mastery.language, purpose: "retention",
          criterion: nil, criterion_version: nil, finding_key: nil)
      end
      reinforcement(user, buckets) + retention
    end
  end

  def self.reinforcement(user, buckets)
    practices = user.finding_practices.scheduled.where(bucket: buckets)
    practices.preload(source_response: %i[daily_exercise review_follow_up_sections review_objections]).filter_map do |practice|
      response = practice.source_response
      next unless response.date < Date.current && response.submitted_at && response.submitted_at < Date.current.beginning_of_day
      next if response.review_follow_up_sections.any? { |row| row.section == practice.section_key }

      source = practice.current_source
      next unless source

      Objective.new(concept: source.concept, bucket: source.bucket, purpose: "reinforcement",
        criterion: source.criterion, criterion_version: source.criterion_version, finding_key: source.finding_key)
    end
  end
  private_class_method :reinforcement
end
