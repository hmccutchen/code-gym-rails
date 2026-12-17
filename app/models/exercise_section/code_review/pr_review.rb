# Design notes: docs/code-notes/app/models/exercise_section/code_review/pr_review.md
module ExerciseSection::CodeReview::PrReview
  MODE = :pr_review
  FIELD = "review_variant".freeze
  VALUE = "pr_review".freeze
  REQUIREMENTS = "requirements".freeze
  FIELDS = [ FIELD, REQUIREMENTS ].freeze
  FILE_RANGE = (2..2).freeze
  LANGUAGE = "ruby_rails".freeze
  MAX_SCENARIO_LENGTH = 400
  MAX_QUESTION_LENGTH = 300
  MAX_REQUIREMENT_LENGTH = 240
  MAX_REASON_LENGTH = 400
  MAX_QUOTE_LENGTH = 240
  MAX_OUTCOME_LENGTH = 80
  REQUIREMENT_COUNT = (1..3).freeze
  EVIDENCE_COUNT = (1..2).freeze
  PATH_PATTERN = %r{\Aapp/(?:[\w-]+/)+[\w-]+\.rb\z}
  PATH_EXAMPLE = "app/services/order_total.rb".freeze
  PATH_RULE = "a .rb file inside a folder under app/, each folder and file name only letters, digits, underscores or hyphens, " \
              "such as #{PATH_EXAMPLE}".freeze
  CASES = %w[acceptable flawed].freeze
  CASE_WEIGHTS = CASES.index_with { 0.20 }.freeze
  SELECTION_WEIGHTS = CASE_WEIGHTS.merge("ordinary" => 0.60).freeze
  INPUT_FIELDS = [ "scenario", "question", "concept", REQUIREMENTS, PlantedKey::FIELD ].freeze
  GUIDED_FIELDS = [ ExerciseSection::GuidedSteps::FIELD, ExerciseSection::GuidedSteps::SYNTHESIS_FIELD ].freeze
  KEY_FIELDS = %w[case evidence reason behavior].freeze
  BEHAVIOR_FIELDS = %w[requirement expected observed].freeze
  EVIDENCE_FIELDS = %w[path quote].freeze
  PROSE_TARGET_SHARE = 0.8
  FAILURES = {
    "pr_review_artifact_invalid" => %w[unexpected_field scenario_unusable question_unusable concept_unusable requirements_unusable files_invalid],
    "pr_review_key_invalid" => %w[key_fields_wrong case_mismatch reason_unusable evidence_count_wrong evidence_entry_malformed
                                  evidence_quote_unusable evidence_path_unknown evidence_quote_unresolved evidence_repeated
                                  behavior_fields_wrong behavior_requirement_invalid behavior_outcome_unusable behavior_case_mismatch]
  }.transform_values(&:freeze).freeze
  RUNG_GUIDANCE = {
    "junior" => "Trace the behavior across both files along a short, direct path, check it against each requirement, and support a review disposition.",
    "mid_level" => "Trace the behavior across both files, evaluate it against the requirements, and support a review disposition.",
    "senior" => "Trace the behavior across both files, judge whether it holds under a constraint the requirements state, and support a review disposition.",
    "principal_engineer" => "Trace the behavior across both files, weigh the change's wider effects using only the stated requirements and shown code, " \
                            "and support a review disposition."
  }.freeze
  BEHAVIOR_GUIDANCE = "Record the one-based requirement number and the expected and observed results for its condition. " \
                      "Use short values in the same form, such as Ruby literals when the excerpts show them. " \
                      "For an acceptable change use requirement 1 and matching results. For a blocker use the violated requirement and different results.".freeze

  def self.key = VALUE

  def self.prose_target(limit) = (limit * PROSE_TARGET_SHARE).floor

  def self.family = ExerciseSection::CodeReview.family

  def self.plan_fields(target: WeightedRoll.pick(CASE_WEIGHTS), **)
    { code_review_mode: MODE, code_review_source: nil, code_review_files: :multi, pr_review_target: target }
  end

  def self.section?(section) = section.is_a?(Hash) && section[FIELD] == VALUE

  def self.delivered?(section, **) = section?(section)

  def self.valid_scope?(language:, rung:, file_range:, source:, target:)
    eligible_context?(language: language, rung: rung, source: source) && file_range == FILE_RANGE && CASES.include?(target)
  end

  def self.select_target(mode:, language:, rung:, source:)
    return unless mode == :application_code && eligible_context?(language: language, rung: rung, source: source)

    target = WeightedRoll.pick(SELECTION_WEIGHTS)
    target if CASES.include?(target)
  end

  def self.eligible_context?(language:, rung:, source: nil, **)
    language == LANGUAGE && KindDifficulty::LEVELS.include?(rung) && source.nil?
  end

  def self.valid_context?(section, **) = context_failure(section, **).nil?

  def self.context_failure(section, file_parts:, guided: false)
    file_fields = FILE_RANGE.end.times.flat_map { |index| file_parts.map { |part| "file_#{index + 1}_#{part}" } }
    return "unexpected_field" unless (section.keys - INPUT_FIELDS - file_fields - (guided ? GUIDED_FIELDS : [])).empty?
    return "scenario_unusable" unless short_line?(section["scenario"], MAX_SCENARIO_LENGTH)
    return "question_unusable" unless short_line?(section["question"], MAX_QUESTION_LENGTH)
    return "concept_unusable" if section.key?("concept") && !short_line?(section["concept"], MAX_REQUIREMENT_LENGTH)

    "requirements_unusable" if public_requirements(section).empty?
  end

  def self.public_requirements(section)
    requirements = section[REQUIREMENTS]
    return [] unless requirements.is_a?(Array) && REQUIREMENT_COUNT.cover?(requirements.size)
    return [] unless requirements.all? { |requirement| short_line?(requirement, MAX_REQUIREMENT_LENGTH) }

    requirements
  end

  def self.valid_files?(files)
    files.all? { |file| file.path.match?(PATH_PATTERN) && Prism.parse(file.code).success? }
  end

  def self.short_line?(value, max)
    value.is_a?(String) && value.present? && value.length <= max && !value.match?(/[[:cntrl:]]/)
  end

  def self.valid_key?(section, target:) = key_failure(section, target: target).nil?

  def self.key_failure(section, target:)
    key = PlantedKey.read(section)
    return "key_fields_wrong" unless key.is_a?(Hash) && key.size == KEY_FIELDS.size && KEY_FIELDS.all? { |field| key.key?(field) }
    return "case_mismatch" unless CASES.include?(target) && key["case"] == target
    return "reason_unusable" unless short_line?(key["reason"], MAX_REASON_LENGTH)

    assessment_failure(section, review_case: target, evidence: key["evidence"], behavior: key["behavior"]) ||
      behavior_case_failure(key["behavior"], target)
  end

  def self.assessment_failure(section, review_case:, evidence:, behavior:)
    return "case_mismatch" unless CASES.include?(review_case)

    [ evidence_check(evidence, section), behavior_check(behavior, section) ].find { |result| result.is_a?(String) }
  end

  def self.behavior_requirement(behavior, section:)
    requirement = behavior_check(behavior, section)
    requirement if requirement.is_a?(Integer)
  end

  def self.evidence_locations(evidence, section:)
    locations = evidence_check(evidence, section)
    locations if locations.is_a?(Array)
  end

  def self.behavior_check(behavior, section)
    return "behavior_fields_wrong" unless behavior.is_a?(Hash) && behavior.size == BEHAVIOR_FIELDS.size && BEHAVIOR_FIELDS.all? { |field| behavior.key?(field) }

    number, expected, observed = behavior.values_at(*BEHAVIOR_FIELDS)
    requirements = section[REQUIREMENTS]
    return "behavior_requirement_invalid" unless requirements.is_a?(Array) && number.is_a?(Integer) && (1..requirements.size).cover?(number)
    return "behavior_outcome_unusable" unless short_line?(expected, MAX_OUTCOME_LENGTH) && short_line?(observed, MAX_OUTCOME_LENGTH)

    number
  end

  def self.behavior_case_failure(behavior, review_case)
    number, expected, observed = behavior.values_at(*BEHAVIOR_FIELDS)
    identical = expected.strip == observed.strip
    matches = review_case == "acceptable" ? number == 1 && identical : !identical
    "behavior_case_mismatch" unless matches
  end

  def self.evidence_check(evidence, section)
    return "evidence_count_wrong" unless evidence.is_a?(Array) && EVIDENCE_COUNT.cover?(evidence.size)

    files = ExerciseSection::CodeReview.files(section).index_by(&:path)
    locations = evidence.map { |entry| evidence_location(entry, files) }
    locations.find { |location| location.is_a?(String) } || (locations.uniq.size == locations.size ? locations : "evidence_repeated")
  end

  def self.evidence_location(entry, files)
    return "evidence_entry_malformed" unless entry.is_a?(Hash) && entry.keys.sort == EVIDENCE_FIELDS.sort
    return "evidence_quote_unusable" unless short_line?(entry["quote"], MAX_QUOTE_LENGTH)

    file = files[entry["path"]]
    return "evidence_path_unknown" unless file

    line = KeyQuote.line(file.code, entry["quote"], language: LANGUAGE)
    line ? [ file.path, line.begin ] : "evidence_quote_unresolved"
  end
  private_class_method :behavior_check, :behavior_case_failure, :evidence_check, :evidence_location
end
