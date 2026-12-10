class RecallObjectivePick
  NEVER_RECALLED = Date.new(1)

  def self.pick(objectives:, encounters:, exercise_concepts:, finding_key:, history:)
    last_recalled = history.group_by { |row| [ row[:concept], row[:bucket] ] }.transform_values { |rows| rows.pluck(:date).max }
    eligible = objectives.select do |objective|
      encounters.key?([ objective.concept, objective.bucket ]) && exercise_concepts.exclude?(objective.concept) &&
        (finding_key.nil? || objective.finding_key != finding_key)
    end
    eligible.min_by do |objective|
      [ last_recalled.fetch([ objective.concept, objective.bucket ], NEVER_RECALLED), objective.purpose == "reinforcement" ? 0 : 1,
        objective.concept, objective.bucket, objective.finding_key.to_s ]
    end
  end
end
