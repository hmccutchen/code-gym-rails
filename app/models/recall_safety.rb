class RecallSafety
  def self.safe?(question, exercise)
    return false unless DailyExercise::LANGUAGES.include?(exercise.language) && exercise.problem_set.is_a?(Hash)

    keys = exercise.active_section_keys
    return false if keys.empty?

    keys.all? do |key|
      kind = ExerciseSection.find(key)
      section = exercise.problem_set[key]
      kind && section.is_a?(Hash) && kind.recall_context?(section) && kind.concept_shown_before_submission?(section) &&
        kind.answer_key_fields.empty? && (section.keys & ExerciseSection.all_answer_key_fields).empty? &&
        question.safe_contexts.include?({ "kind" => key, "concept" => section["concept"] }) &&
        ConceptVocabulary.for_section(key, exercise.language).include?(section["concept"]) &&
        !question.conflict_concepts.include?(section["concept"]) && !conflicts?(question, section)
    end
  end

  def self.conflicts?(question, section)
    content = strings(section).join(" ").downcase.tr("_", " ")
    question.conflict_terms.any? { |term| content.include?(term.downcase.tr("_", " ")) }
  end

  def self.strings(value)
    case value
    when Hash then value.values.flat_map { |item| strings(item) }
    when Array then value.flat_map { |item| strings(item) }
    when String then [ value ]
    else []
    end
  end
  private_class_method :conflicts?, :strings
end
