# Design notes: docs/code-notes/app/models/exercise_section/debugging/stages.md
module ExerciseSection::Debugging::Stages
  KEY_FIELD = "stages".freeze
  REVEALED_FIELD = "revealed_stages".freeze
  FROZEN_FIELD = "frozen_stages".freeze
  SYMPTOM_FIELD = "symptom".freeze
  COUNT = (2..3).freeze
  HIDDEN_COUNT = ((COUNT.min - 1)..(COUNT.max - 1)).freeze

  HINT_FIELD = ExerciseSection::Debugging::Guided::HINT_FIELD

  Stage = Data.define(:number, :prompt, :evidence, :hint) do
    def to_h = { "number" => number, "prompt" => prompt, "evidence" => evidence }.merge(hint ? { HINT_FIELD => hint } : {})
  end

  def self.all(section)
    return [] unless section.is_a?(Hash) && text?(section["question"])

    first = Stage.new(number: 1, prompt: section["question"], evidence: section[SYMPTOM_FIELD].to_s, hint: hint_text(section))
    [ first, *hidden(section) ].first(COUNT.max)
  end

  def self.hidden(section)
    key = section[ExerciseSection::Debugging::ANSWER_KEY_FIELD]
    entries = key.is_a?(Hash) && key[KEY_FIELD].is_a?(Array) ? key[KEY_FIELD] : []
    entries.take_while { |entry| entry.is_a?(Hash) && text?(entry["prompt"]) && text?(entry["evidence"]) }.map.with_index(2) do |entry, number|
      Stage.new(number: number, prompt: entry["prompt"], evidence: entry["evidence"], hint: hint_text(entry))
    end
  end

  def self.hint_text(entry) = text?(entry[HINT_FIELD]) ? entry[HINT_FIELD] : nil
  private_class_method :hidden, :hint_text

  def self.count(section) = all(section).size

  def self.open_stage(section, frozen_count) = frozen_count.to_i.clamp(0, [ count(section) - 1, 0 ].max) + 1

  def self.visible(section, through:)
    return section unless section.is_a?(Hash)

    revealed = all(section).select { |stage| (2..through.to_i).cover?(stage.number) }.map(&:to_h)
    ExerciseSection.section_without_answer_keys(section).merge(REVEALED_FIELD => revealed)
  end

  def self.revealed(visible_section)
    stages = visible_section.is_a?(Hash) ? visible_section[REVEALED_FIELD] : nil
    stages.is_a?(Array) ? stages.select { |stage| stage.is_a?(Hash) } : []
  end

  def self.hint(visible_section, number)
    return unless visible_section.is_a?(Hash)
    return hint_text(visible_section) if number == 1

    revealed(visible_section).find { |stage| stage["number"] == number }&.then { |stage| hint_text(stage) }
  end

  def self.frozen_answers(section)
    stages = section.is_a?(Hash) ? section[FROZEN_FIELD] : nil
    stages.is_a?(Array) ? stages.map { |stage| stage["answer"].to_s } : []
  end

  def self.text?(value) = value.is_a?(String) && value.strip.present?
  private_class_method :text?
end
