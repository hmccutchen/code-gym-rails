module SectionKindGuideHelper
  # Memoized for the request: every section on the answer form asks the same question.
  def kind_about_on_form?(key)
    @answered_kinds ||= DailyResponse.answered_kinds_for(current_user)
    @answered_kinds.exclude?(key.to_s)
  end

  def section_guide_lesson(key, data, submitted:, scheduled:)
    guided_start = !submitted && !scheduled && ExerciseSection::SupportModes.guided?(data)
    LearnLessons.for_kind(key) || (LearnLessons.for_guided_kind(key) if guided_start)
  end
end
