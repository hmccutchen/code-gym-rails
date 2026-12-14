class PracticeLevelEvidence
  RECENT_COUNT = 3
  Entry = Data.define(:response_id, :date, :section_key, :requested_level, :recorded_level, :reduced, :support_mode, :practice_adjustment, :demand_status, :demand_reason, :demand_quote)

  def self.for(user)
    responses = user.daily_responses.submitted.with_ai_ratings_only(:id, :user_id, :daily_exercise_id, :date, :submitted_at, :answers, :section_ratings, :debugging_stages).preload(:daily_exercise).order(date: :desc, id: :desc).limit(RECENT_COUNT)
    responses.flat_map do |response|
      next [] unless response.daily_exercise.user_id == user.id

      response.assessed_sections.intersection(response.answered_sections).filter_map { |key| entry(response, key) }
    end.first(RECENT_COUNT)
  end

  def self.entry(response, key)
    data = response.section_data(key)
    return unless data.is_a?(Hash)

    notes = response.daily_exercise.plan_notes
    rungs = notes["kind_rungs"] if notes.is_a?(Hash)
    requested = rungs[key] if rungs.is_a?(Hash)
    demand = DemandJudgment.verified(DemandJudgment.entries(notes)[key], kind: ExerciseSection.for(key), section: data, rung: requested, notes: notes)
    Entry.new(response_id: response.id, date: response.date, section_key: key,
      requested_level: valid_level(requested), recorded_level: valid_level(data["pitched_at"]), reduced: SectionDemand.reduced?(data),
      support_mode: data["support_mode"].presence_in(ExerciseSection::SupportModes::MODES),
      practice_adjustment: data["practice_adjustment"].presence_in(PracticeSchedule::Note::ADJUSTMENTS),
      demand_status: demand&.fetch("status"), demand_reason: demand&.fetch("reason"), demand_quote: demand&.fetch("artifact_quote"))
  end

  def self.valid_level(value)
    value if KindDifficulty::LEVELS.include?(value)
  end
  private_class_method :entry, :valid_level
end
