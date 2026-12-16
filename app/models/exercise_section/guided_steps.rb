# Design notes: docs/code-notes/app/models/exercise_section/guided_steps.md
module ExerciseSection::GuidedSteps
  FIELD = "parts".freeze
  SYNTHESIS_FIELD = "synthesis".freeze
  SYNTHESIS_ID = "synthesis".freeze
  KEY_FIELD = "parts".freeze
  ANSWER_KEY_FIELD = PlantedKey::FIELD
  SHORT_TEXT_HEADROOM = 40 # The prompt asks for less than the boundary allows, since a provider overshoots a stated length.

  Role = Data.define(:name, :choice, :asks, :rule) do
    def initialize(rule: nil, **) = super
  end

  Config = Data.define(:noun, :part_count, :other_option_count, :short_text_length, :key_text_length, :choices,
                       :step_examples, :fit_basis, :miss_basis, :step_order, :reveal_after_first) do
    def initialize(step_order: nil, reveal_after_first: false, **) = super

    def option_ids = ("a"..).first(other_option_count.max + 1)

    def max_written_length = StructuredAnswer.written_share(part_count.max + 1)

    def short_text_target = short_text_length - SHORT_TEXT_HEADROOM
  end

  def self.provided?(section) = section.key?(FIELD) || section.key?(SYNTHESIS_FIELD)

  def self.usable?(section, config) = unusable_reason(section, config).nil?

  def self.unusable_reason(section, config)
    parts = section[FIELD]
    return "parts is not a list" unless parts.is_a?(Array)
    return "has #{counted(parts, 'step')}, needs #{range(config.part_count)}" unless config.part_count.cover?(parts.size)

    text_reason("synthesis", section[SYNTHESIS_FIELD], config.short_text_length) ||
      parts.each_with_index.lazy.filter_map { |part, index| part_reason(part, "step #{index + 1}", config) }.first ||
      order_reason(parts, config.step_order)
  end

  def self.order_reason(parts, order)
    index = order&.each_index&.find { |position| order[position].choice != choice?(parts[position]) }
    return unless index

    step = "step #{index + 1}"
    order[index].choice ? "#{step} is a written answer, and it must offer options" : "#{step} offers options, and it must be a written answer"
  end

  def self.part_reason(part, step, config)
    return "#{step} is not an object" unless part.is_a?(Hash)

    text_reason("#{step} prompt", part["prompt"], config.short_text_length) || (choice_reason(part, step, config) if choice?(part))
  end

  def self.choice_reason(part, step, config)
    return "#{step} offers options in a kind without choices" unless config.choices

    text_reason("#{step} best option", part["best_option"], config.short_text_length) ||
      text_reason("#{step} why", part["why"], config.key_text_length) || other_options_reason(part["other_options"], step, config)
  end

  def self.other_options_reason(others, step, config)
    return "#{step} other options is not a list" unless others.is_a?(Array)
    unless config.other_option_count.cover?(others.size)
      return "#{step} has #{counted(others, 'other option')}, needs #{range(config.other_option_count)}"
    end

    others.each_with_index.lazy.filter_map do |option, index|
      text_reason("#{step} other option #{index + 1}", option, config.short_text_length)
    end.first
  end

  def self.text_reason(label, value, max)
    return if PlantedKey.text_within?(value, max)

    text = PlantedKey.text(value)
    text ? "#{label} runs #{text.length} characters, past #{max}" : "#{label} is missing"
  end

  def self.counted(list, noun) = "#{list.size} #{noun.pluralize(list.size)}"

  def self.range(count) = count.min == count.max ? count.min.to_s : "#{count.min}-#{count.max}"
  private_class_method :part_reason, :choice_reason, :other_options_reason, :order_reason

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

  Reveal = Data.define(:lead_id, :holdable_ids, :held_ids) do
    def held? = held_ids.any?
  end

  def self.reveal(section, answer, config)
    lead, *rest = read(section, answer)
    holdable = config.reveal_after_first ? rest.reject { |step| step.id == SYNTHESIS_ID }.map(&:id) : []
    return Reveal.new(lead_id: nil, holdable_ids: [], held_ids: []) if holdable.empty?

    Reveal.new(lead_id: lead.id, holdable_ids: holdable, held_ids: lead.given.present? ? [] : holdable)
  end

  def self.visible(section, answer, config)
    held = reveal(section, answer, config).held_ids
    held.empty? ? section : section.merge(FIELD => section[FIELD].reject { |part| held.include?(part["id"]) })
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
