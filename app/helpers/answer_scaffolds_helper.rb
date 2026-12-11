module AnswerScaffoldsHelper
  def empty_unrated_draft_sections(response)
    response.section_keys.select do |key|
      response.answers.fetch(key, "") == "" && !response.section_ratings.key?(key)
    end
  end

  # `.presence` offers the scaffold again to a deliberately blanked answer (see DailyResponse.normalize_answers).
  def answer_starting_value(response, section, draft = response.answers[section.to_s], section_data = response.section_with_stages(section))
    draft.presence ||
      ExerciseSection.find(section)&.scaffold_template(section_data)
  end
end
