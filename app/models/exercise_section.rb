# Design notes: docs/code-notes/app/models/exercise_section.md
class ExerciseSection
  InvalidGrade = Class.new(StandardError)

  MAX_SCAFFOLD_LABELS       = 4
  MAX_SCAFFOLD_LABEL_LENGTH = 80

  MAX_TEACHING_NOTE_LENGTH = 600

  # Its own fact rather than the slot count: a second daily kind adds a slot without making a day longer.
  MAX_SECTIONS = 4

  def self.usable_teaching_note?(note)
    note.is_a?(String) && note.length <= MAX_TEACHING_NOTE_LENGTH
  end

  def self.all
    [ CodeReview, DesignComparison, Pattern, Challenge, Architecture, SecurityReview, ParsonsProblem,
      PlanReview, AmbiguityHunt, PseudocodeToCode, SystemDesign, Debugging ]
  end

  def self.offered
    all.select(&:offered?)
  end

  def self.offered_keys
    offered.map(&:key)
  end

  def self.ingest_variant_kind(mode:)
    all.find { |kind| kind.ingest_variant?(mode: mode) }
  end

  def self.keys
    all.map(&:key)
  end

  def self.default_daily
    all.select(&:default_daily?)
  end

  def self.thirds
    [ Architecture, SecurityReview, Challenge, ParsonsProblem, SystemDesign ]
  end

  def self.fourths
    [ PlanReview, AmbiguityHunt, PseudocodeToCode, Debugging ]
  end

  def self.present?(problem_set, key)
    problem_set[key].is_a?(Hash)
  end

  def self.resolved_key(problem_set, kinds)
    kinds.map(&:key).find { |key| present?(problem_set, key) }
  end

  def self.resolved_keys(problem_set, daily:)
    layout(daily: daily).values.filter_map { |kinds| resolved_key(problem_set, kinds) }.first(MAX_SECTIONS)
  end

  def self.daily_sections_share?(problem_set, concept, daily:)
    concept.present? && daily.any? && daily.all? { |kind| present?(problem_set, kind.key) && problem_set[kind.key]["concept"] == concept }
  end

  def self.layout(daily:)
    daily.to_h { |kind| [ kind.key.to_sym, [ kind ] ] }.merge(optional_slots(daily: daily))
  end

  def self.optional_slots(daily:)
    pooled = { pattern: [ Pattern ], third: thirds, fourth: fourths }
      .merge((default_daily - daily).to_h { |kind| [ kind.key.to_sym, [ kind ] ] })

    pooled.transform_values { |kinds| kinds - daily }.reject { |_slot, kinds| kinds.empty? }
  end

  def self.pickable(daily:)
    all & (daily + optional_slots(daily: daily).values.flatten)
  end

  def self.slot_for(kind, daily:)
    layout(daily: daily).find { |_slot, kinds| kinds.include?(kind) }&.first
  end

  def self.all_answer_key_fields
    all.flat_map(&:answer_key_fields).uniq
  end

  def self.without_answer_keys(problem_set)
    problem_set.transform_values do |section|
      section.is_a?(Hash) ? section_without_answer_keys(section) : section
    end
  end

  def self.section_without_answer_keys(section)
    section.except(*all_answer_key_fields)
  end

  def self.rotatable(daily:)
    optional_slots(daily: daily).values.flatten
  end

  def self.find(key)
    all.find { |section| section.key == key.to_s }
  end

  def self.for(key)
    find(key) || self
  end

  class << self
    def practice_guidance(mode:)
      "Keep this kind's format, counts, hidden answers and required reasoning task; do not reveal its solution."
    end

    def difficulty_definition(rung:, mode: nil, section: nil)
      DifficultyDefinition.new(rung: rung, expectation: self::RUNG_GUIDANCE.fetch(rung))
    end

    def key
      @key ||= name.demodulize.underscore.freeze
    end

    def fourth?
      ExerciseSection.fourths.include?(self)
    end

    def default_daily?
      false
    end

    def offered? = true

    def vocabulary_key
      :concepts
    end

    def excluded_vocabulary_keys
      []
    end

    def narrow_vocabulary(vocabulary, rung: nil)
      vocabulary
    end

    def family
      raise NotImplementedError, "#{self} must name its family"
    end

    def addition_variants = []

    def addition_variant(key) = addition_variants.find { |variant| variant.key == key }

    def standing_variants = []

    def standing_variant(key) = standing_variants.find { |variant| variant.key == key }

    def type_control? = standing_variants.any?

    def support_variants = []

    def support_mode?(mode) = support_variants.any? { |variant| variant.mode == mode }

    def support_choice_apart? = support_variants.any? && (standing_variants & support_variants).empty?

    def select_delivery_variant(plan:, language:, rung:) = plan

    def planning_host?(mode:) = true

    def finding_host?(_plan, files:) = false

    def finding_artifact?(_section) = false

    def demand_mode(_plan) = nil

    def demand_quote_fields = []

    def demand_supported?(_section, mode:) = false

    def finding_shape = {}

    def finding_fields = finding_shape.keys - answer_key_fields

    def immediate_finding? = true

    def finding_judge_note = nil

    def historical_finding_citation(**) = nil

    def concept_shown_before_submission?(_section) = true

    def concept_hidden_in_plan?(mode:) = !concept_shown_before_submission?(nil)

    def recall_context?(_section) = false

    def glossary_shown_before_submission? = true

    def duck_concept_examples? = false

    def mastery_evidence?(section) = !ExerciseSection::SupportModes.guided?(section)

    def adaptation_evidence?(_section) = true

    def ships_unjudged?(_section) = true

    def planted_key? = false

    def answer_key_fields
      planted_key? ? [ PlantedKey::FIELD ] : []
    end

    def code_fields
      []
    end

    def arrange!(section, **)
    end

    def ingest_variant?(mode:) = false

    def ingest_variant_fields = []

    # Refuses an unusable section through .refuse! with a code from .refusal_codes; ingest then leaves out only that section.
    def reject_unusable!(section, **)
    end

    def refusal_codes = []

    def refusal_failures = {}

    def shown_lines(code) = code.lines.count { |line| line.strip.present? }

    def usable_text?(value) = !PlantedKey.text(value).nil?

    def refuse!(code, message, failure: nil)
      raise ArgumentError, "#{code} with failure #{failure.inspect} is not a refusal #{name} lists" unless refusal_codes.include?(code) && refusal_failures.fetch(code, [ nil ]).include?(failure)

      raise ProviderError::UnusableSectionError.new(failure ? "#{message} (#{failure})" : message, code: "#{key}.#{code}", failure: failure)
    end

    # Indentation is part of the contract: first line unindented, fields at 4, closing brace at 2.
    def schema_fragment(label:, file_range: 1..1)
      raise NotImplementedError, "#{self} must implement .schema_fragment"
    end

    def review_context(section:, answer:, rating:)
      raise NotImplementedError, "#{self} must implement .review_context"
    end

    def answer_lines(answer, rating)
      "#{UserText.labelled('Their answer:', answer)}\n" \
      "Their self-rating: #{rating.presence || '(none given)'}"
    end

    def grading_note(section:, answer:)
      ""
    end

    def walkthrough_note(section:)
      ""
    end

    def prompt_context(_section) = nil

    # Every kind gets the same context and states only its own vocabulary (#81); absorb unread values with `**`.
    def generation_guidance(vocabulary:, label:, mode: nil, artifact: nil, test_framework: nil, source: nil, rung: nil, alongside: [],
                            file_range: 1..1, code_style: nil)
      raise NotImplementedError, "#{self} must implement .generation_guidance"
    end

    def improved_code?
      true
    end

    def fixed_rating(section:, answer:)
      nil
    end

    def rating_fixed?
      false
    end

    def judge_task
      raise NotImplementedError, "#{name} must state its task"
    end

    def discovery?
      false
    end

    def prose_fields
      %w[title scenario question teaching_note]
    end

    def judge_guidance = nil

    def judge_task_for(_section) = judge_task

    def reference_check_guidance = nil

    def judge_guidance_for(_section) = judge_guidance

    def presentation_key(_section) = nil

    def grading_variant(_section) = nil

    def judge_variant(_section) = nil

    def judge_hidden_fields = []

    def judge_visible(section)
      ExerciseSection.section_without_answer_keys(section).except(*ProblemSetIngest::SERVER_STAMPS, *judge_hidden_fields)
    end

    def judge_attachment(section) = nil

    def rejudge_edits?
      false
    end

    def judge_solve_options
      nil
    end

    def keyed_solve(section)
      raise NotImplementedError, "#{self} has judge_solve_options and must name the solve its key gives"
    end

    def solve_matches_key?(section, solve)
      keyed_solve(section) == solve
    end

    def translated_before_grading?
      false
    end

    def improved_code_label
      "Improved code"
    end

    def improved_code_instruction(section:, answered:)
      improved_code? ? "the #{improved_code_label.downcase} for this section" : "must be an empty string for this section"
    end

    def improved_code_prose?
      false
    end

    def miss_reason
      nil
    end

    def body_partial
      "responses/bodies/#{key}"
    end

    def titled_label?
      true
    end

    def answer_partial
      "responses/answers/textarea"
    end

    def answer_class
      "answer"
    end

    def reference_opens_before_answer?(_section)
      true
    end

    def diagrammable?
      false
    end

    def default_scaffold
      nil
    end

    def scaffolded?
      default_scaffold.present?
    end

    def scaffold_labels(section_data)
      return [] unless scaffolded?

      normalize_scaffold(section_data.is_a?(Hash) ? section_data["answer_scaffold"] : nil)
        .presence || default_scaffold
    end

    def label_lines(section_data) = scaffold_labels(section_data)

    def normalize_scaffold(raw)
      PlantedKey.list(raw, max: MAX_SCAFFOLD_LABELS) { |label| PlantedKey.text(label)&.truncate(MAX_SCAFFOLD_LABEL_LENGTH) }
    end

    def scaffold_template(section_data = nil)
      labels = scaffold_labels(section_data)
      return nil if labels.empty?

      labels.join("\n\n\n") + "\n"
    end

    def answered?(value, section_data = nil)
      substantive_answer(value, section_data).present?
    end

    def answer_for(value, section_data = nil)
      value if answered?(value, section_data)
    end

    def answer_in_words(value, section_data = nil) = answer_for(value, section_data)

    def stage_count(_section) = 1

    def staged?(section) = stage_count(section) > 1

    def open_stage(_section, _frozen_count) = 1

    def visible(section, through: nil, answer: nil) = section.is_a?(Hash) ? ExerciseSection.section_without_answer_keys(section) : section

    def with_frozen_stages(section_data, _stages) = section_data

    def clean_answer(value, section_data: nil)
      UserText.clean(value, limit: UserText::MAX_ANSWER_LENGTH)
    end

    def decode_answer(value, exercise: nil, key: nil, section_data: nil)
      value
    end

    def substantive_answer(value, section_data = nil)
      text   = value.to_s
      labels = label_lines(section_data)
      return text.strip if labels.empty?

      text.lines.reject { |line| labels.include?(line.strip) }.join.strip
    end
  end
  private_class_method :shown_lines, :usable_text?, :refuse!
end
