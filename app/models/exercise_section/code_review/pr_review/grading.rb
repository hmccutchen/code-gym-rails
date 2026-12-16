module ExerciseSection::CodeReview::PrReview::Grading
  PrReview = ExerciseSection::CodeReview::PrReview
  Kind = ExerciseSection::CodeReview
  FEEDBACK_FIELDS = %w[comprehension evidence disposition].freeze
  RATING_CAPS = { "sound" => "strong", "essential_gap" => "developing", "main_point_missed" => "beginner" }.freeze

  def self.public_feedback(review, locale: I18n.locale)
    FEEDBACK_FIELDS.filter_map do |field|
      text = review[field]
      next unless PrReview.short_line?(text, PrReview::MAX_REASON_LENGTH)

      [ I18n.t("sections.#{PrReview::VALUE}.feedback.#{field}", locale: locale), text ]
    end
  end

  def self.public_context(section:, answer:, rating:)
    [
      "PR Review description: #{section['scenario']}",
      Kind.requirements_context(section),
      "PR Review question: #{section['question']}",
      Kind.files_context(section), Kind.answer_lines(answer_in_words(section, answer), rating)
    ].compact.join("\n")
  end

  def self.answer_in_words(section, answer)
    return answer unless ExerciseSection::SupportModes.guided?(section)

    ExerciseSection::GuidedSteps.in_words(section, answer) || answer
  end

  def self.gradable?(section, language:)
    return false unless PrReview.section?(section) && language == "ruby_rails" && KindDifficulty::LEVELS.include?(section["pitched_at"])

    changed_fields = PrReview::FILE_RANGE.end.times.map { |index| "file_#{index + 1}_changed_lines" }
    input = section.except(*ProblemSetIngest::SERVER_STAMPS, PrReview::FIELD, *changed_fields)
    return false unless PrReview.valid_context?(input, file_parts: Kind::FILE_PARTS, guided: ExerciseSection::SupportModes.guided?(section))

    files = Kind.files(section)
    return false unless valid_files?(files, section, changed_fields)

    key = PlantedKey.read(section)
    key.is_a?(Hash) && PrReview.valid_key?(section, target: key["case"])
  end

  def self.unavailable
    {
      "ungradable" => true, "comprehension" => "Your answer was saved.",
      "evidence" => "The review could not be verified against the available artifact.",
      "disposition" => "An overall rating was withheld."
    }
  end

  def self.graded?(review) = review.is_a?(Hash) && review["ungradable"] == false && review["rating"].present?

  def self.skipped
    {
      "ungradable" => false, "comprehension" => "Trace the behavior from the service into its caller.",
      "evidence" => "Connect the visible code to each stated requirement.",
      "disposition" => "Explain how the supported findings affect your review decision."
    }
  end

  def self.parse(raw, section:)
    feedback = raw.slice(*FEEDBACK_FIELDS)
    ungradable = raw["ungradable"]
    key = PlantedKey.read!(section)
    valid_feedback = FEEDBACK_FIELDS.all? { |field| PrReview.short_line?(feedback[field], PrReview::MAX_REASON_LENGTH) }
    raise ExerciseSection::InvalidGrade, "Invalid PR Review feedback" unless valid_feedback

    return feedback.merge("ungradable" => true) if ungradable.equal?(true)
    raise ExerciseSection::InvalidGrade, "Missing PR Review grade status" unless ungradable.equal?(false)

    case_name, assessment, rating = raw.values_at("artifact_case", "assessment", "rating")
    ranks = ConceptMastery::AI_RATING_RANK
    unless PrReview::CASES.include?(case_name) && RATING_CAPS.key?(assessment) && ranks.key?(rating)
      raise ExerciseSection::InvalidGrade, "Invalid PR Review grade"
    end

    return unavailable unless case_name == key.fetch("case")

    rating = [ rating, RATING_CAPS.fetch(assessment) ].min_by { |candidate| ranks.fetch(candidate) }
    feedback.merge("ungradable" => false, "rating" => rating, "rubric" => ReviewedSectionResults::RUBRIC_VERSION)
  end

  def self.valid_files?(files, section, changed_fields)
    return false unless PrReview::FILE_RANGE.cover?(files.size) && files.map(&:path).uniq.size == files.size
    return false unless PrReview.valid_files?(files) && files.all? { |file| file.path.size <= Kind::MAX_PATH_LENGTH }
    return false unless files.any? { |file| file.changed.any? }

    sizes = Kind.file_line_counts(files)
    return false if sizes.max > Kind::MAX_FILE_LINES || sizes.sum > Kind::MAX_SNIPPET_LINES

    files.zip(changed_fields).all? do |file, field|
      lines = section[field]
      lines.is_a?(Array) && lines.uniq.size == lines.size &&
        lines.all? { |line| line.is_a?(Integer) && (1..file.code.lines.size).cover?(line) && file.code.lines.fetch(line - 1).present? }
    end
  end
  private_class_method :valid_files?, :answer_in_words
end
