# Design notes: docs/code-notes/app/models/exercise_section/system_design/parts.md
module ExerciseSection::SystemDesign::Parts
  FIELD = "parts".freeze
  SYNTHESIS_FIELD = "synthesis".freeze
  SYNTHESIS_ID = "synthesis".freeze
  PART_COUNT = (3..5).freeze
  OTHER_OPTION_COUNT = (1..2).freeze
  OPTION_IDS = ("a"..).first(OTHER_OPTION_COUNT.max + 1).freeze
  KEY_FIELD = "parts".freeze

  # Each written part's share of the one answer string, halved for JSON escaping and less room for the encoding.
  MAX_WRITTEN_LENGTH = (UserText::MAX_ANSWER_LENGTH - 1_000) / (2 * (PART_COUNT.max + 1))

  def self.provided?(section) = section.key?(FIELD) || section.key?(SYNTHESIS_FIELD)

  def self.usable?(section, short_text:, key_text:)
    parts = section[FIELD]
    parts.is_a?(Array) && PART_COUNT.cover?(parts.size) && short_text.call(section[SYNTHESIS_FIELD]) &&
      parts.all? { |part| usable_part?(part, short_text, key_text) }
  end

  def self.usable_part?(part, short_text, key_text)
    return false unless part.is_a?(Hash) && short_text.call(part["prompt"])
    return true unless choice?(part)

    others = part["other_options"]
    short_text.call(part["best_option"]) && key_text.call(part["why"]) &&
      others.is_a?(Array) && OTHER_OPTION_COUNT.cover?(others.size) && others.all? { |option| short_text.call(option) }
  end
  private_class_method :usable_part?

  def self.choice?(part) = part.key?("best_option") || part.key?("other_options")

  # Moves each choice's best option into the answer key under the id of the position the roll gave it.
  def self.arrange!(section, shuffle:)
    raw = section.delete(FIELD)
    synthesis = section.delete(SYNTHESIS_FIELD)
    return unless raw.is_a?(Array)

    keyed = {}
    parts = raw.each_with_index.map do |part, index|
      id = "part_#{index + 1}"
      next { "id" => id, "prompt" => part["prompt"].strip } unless choice?(part)

      best = part["best_option"].strip
      texts = shuffle.call([ best, *part["other_options"].map(&:strip) ])
      options = texts.each_with_index.map { |text, position| { "id" => OPTION_IDS.fetch(position), "text" => text } }
      keyed[id] = { "best" => options.find { |option| option["text"] == best }.fetch("id"), "why" => part["why"].strip }
      { "id" => id, "prompt" => part["prompt"].strip, "options" => options }
    end
    section[FIELD] = parts + [ { "id" => SYNTHESIS_ID, "prompt" => synthesis.strip } ]
    keyed
  end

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
    key = section.is_a?(Hash) ? section[ExerciseSection::SystemDesign::ANSWER_KEY_FIELD] : nil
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
end
