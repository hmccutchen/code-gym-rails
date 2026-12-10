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

  def self.stored(section)
    parts = section.is_a?(Hash) ? section[FIELD] : nil
    parts.is_a?(Array) && parts.all? { |part| part.is_a?(Hash) && part["id"].is_a?(String) } ? parts : []
  end

  def self.options(part) = part["options"].is_a?(Array) ? part["options"].select { |option| option.is_a?(Hash) } : []

  def self.option_text(part, id) = options(part).find { |option| option["id"] == id }&.fetch("text", nil)

  def self.answers(section, answer) = StructuredAnswer.decode(answer.to_s, section) || {}

  def self.context(section)
    stored(section).map.with_index(1) do |part, number|
      choices = options(part).map { |option| "#{option["id"].upcase}. #{option["text"]}" }
      [ "Part #{number}: #{part["prompt"]}", ("Options: #{choices.join(' | ')}" if choices.any?) ].compact.join("\n")
    end.join("\n").presence
  end
end
