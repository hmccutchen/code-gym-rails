# Design notes: docs/code-notes/app/models/exercise_section/guided_steps.md
module ExerciseSection::GuidedSteps
  FIELD = "parts".freeze
  SYNTHESIS_FIELD = "synthesis".freeze
  SYNTHESIS_ID = "synthesis".freeze
  KEY_FIELD = "parts".freeze
  ANSWER_KEY_FIELD = "answer_key".freeze

  Config = Data.define(:noun, :part_count, :other_option_count, :short_text_length, :key_text_length, :choices,
                       :step_examples, :fit_basis, :miss_basis) do
    def option_ids = ("a"..).first(other_option_count.max + 1)

    def max_written_length = StructuredAnswer.written_share(part_count.max + 1)

    def short_text?(value) = PlantedKey.text_within?(value, short_text_length)

    def key_text?(value) = PlantedKey.text_within?(value, key_text_length)
  end

  def self.provided?(section) = section.key?(FIELD) || section.key?(SYNTHESIS_FIELD)

  def self.usable?(section, config)
    parts = section[FIELD]
    parts.is_a?(Array) && config.part_count.cover?(parts.size) && config.short_text?(section[SYNTHESIS_FIELD]) &&
      parts.all? { |part| usable_part?(part, config) }
  end

  def self.usable_part?(part, config)
    return false unless part.is_a?(Hash) && config.short_text?(part["prompt"])
    return true unless choice?(part)

    others = part["other_options"]
    config.choices && config.short_text?(part["best_option"]) && config.key_text?(part["why"]) &&
      others.is_a?(Array) && config.other_option_count.cover?(others.size) && others.all? { |option| config.short_text?(option) }
  end
  private_class_method :usable_part?

  def self.choice?(part) = part.key?("best_option") || part.key?("other_options")

  SCAFFOLD_FIELD = "answer_scaffold".freeze

  # Stores only the server-built key: the kind's own entries (`key:`) and, for a kind with choices, each step's best option.
  def self.arrange!(section, config, shuffle:, key: {})
    raw = section.delete(FIELD)
    synthesis = section.delete(SYNTHESIS_FIELD)
    keyed = raw.is_a?(Array) ? arrange_steps!(section, raw, synthesis, config, shuffle) : nil
    store_key!(section, keyed && config.choices ? key.merge(KEY_FIELD => keyed) : key)
  end

  def self.arrange_steps!(section, raw, synthesis, config, shuffle)
    keyed = {}
    parts = raw.each_with_index.map do |part, index|
      id = "part_#{index + 1}"
      next { "id" => id, "prompt" => part["prompt"].strip } unless choice?(part)

      best = part["best_option"].strip
      texts = shuffle.call([ best, *part["other_options"].map(&:strip) ])
      options = texts.each_with_index.map { |text, position| { "id" => config.option_ids.fetch(position), "text" => text } }
      keyed[id] = { "best" => options.find { |option| option["text"] == best }.fetch("id"), "why" => part["why"].strip }
      { "id" => id, "prompt" => part["prompt"].strip, "options" => options }
    end
    section.delete(SCAFFOLD_FIELD)
    section[FIELD] = parts + [ { "id" => SYNTHESIS_ID, "prompt" => synthesis.strip } ]
    keyed
  end

  def self.store_key!(section, key)
    key.any? ? section[ANSWER_KEY_FIELD] = key : section.delete(ANSWER_KEY_FIELD)
  end
  private_class_method :arrange_steps!, :store_key!

  Step = Data.define(:number, :id, :prompt, :options, :given, :key) do
    def choice? = options.any?

    def option_text(option_id) = options.find { |option| option["id"] == option_id }&.fetch("text", nil)

    def chosen_text = option_text(given)

    def sample_text = key.is_a?(Hash) ? option_text(key["best"]) : nil

    def choices_line = "Options: #{options.map { |option| "#{option["id"].to_s.upcase}. #{option["text"]}" }.join(' | ')}"

    def in_words
      answer = choice? ? chosen_text : given
      "Step #{number}: #{prompt}\n#{choice? ? 'Their choice' : 'Their answer'}: #{answer.presence || '(none)'}"
    end
  end

  def self.read(section, answer = nil)
    given = StructuredAnswer.decode(answer.to_s, section) || {}
    key = section.is_a?(Hash) ? section[ANSWER_KEY_FIELD] : nil
    keyed = key.is_a?(Hash) ? key[KEY_FIELD] : nil
    (StructuredAnswer.steps(section) || []).map.with_index(1) do |part, number|
      Step.new(number: number, id: part["id"], prompt: part["prompt"], options: StructuredAnswer.options(part) || [],
               given: given[part["id"]], key: keyed.is_a?(Hash) ? keyed[part["id"]] : nil)
    end
  end

  def self.in_words(section, answer)
    return unless StructuredAnswer.decode(answer.to_s, section)

    read(section, answer).map(&:in_words).join("\n")
  end

  def self.context(section)
    read(section).map do |step|
      [ "Part #{step.number}: #{step.prompt}", (step.choices_line if step.choice?) ].compact.join("\n")
    end.join("\n").presence
  end

  def self.answer_lines(section, answer, config)
    steps = read(section, answer)
    return guided_answer_lines(steps, config) if steps.any?

    "Support: Independent (no breakdown of the #{config.noun} was given).\n#{UserText.labelled('Their answer:', answer)}"
  end

  def self.guided_answer_lines(steps, config)
    lines = steps.map { |step| [ "Step #{step.number}: #{step.prompt}", step_lines(step, config) ].join("\n") }
    "Support: Guided (the engineer answered these steps).\n#{lines.join("\n")}"
  end

  def self.step_lines(step, config)
    return UserText.labelled("Their answer:", step.given) unless step.choice?

    sample = step.key.is_a?(Hash) ? "The sample #{config.noun} chose #{step.key["best"].to_s.upcase}. Why: #{step.key["why"]}" : "(no key)"
    "#{step.choices_line}\nAnswer key (hidden from the engineer, known here for grading): #{sample}\n" \
      "Their choice: #{step.chosen_text ? "#{step.given.upcase}. #{step.chosen_text}" : '(none)'}"
  end
  private_class_method :guided_answer_lines, :step_lines
end
