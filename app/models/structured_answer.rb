# Design notes: docs/code-notes/app/models/structured_answer.md
module StructuredAnswer
  PREFIX = "parts:".freeze

  module Kind
    def decode_answer(value, section_data: nil, **)
      return super unless StructuredAnswer.structured?(value, section_data)

      parts = StructuredAnswer.decode(value, section_data)
      StructuredAnswer.encode(parts, section_data) if parts
    end

    def substantive_answer(value, section_data = nil)
      return super unless StructuredAnswer.structured?(value, section_data)

      StructuredAnswer.decode(value, section_data)&.values&.any?(&:present?) ? value.strip : ""
    end
  end

  def self.structured?(value, section_data) = value.is_a?(String) && value.start_with?(PREFIX) && !part_choices(section_data).nil?

  def self.decode(value, section_data)
    return unless structured?(value, section_data)

    parts = parse(value.delete_prefix(PREFIX))
    known = part_choices(section_data)
    return unless parts && parts.all? { |id, answer| fits?(known, id, answer) }

    known.keys.select { |id| parts.key?(id) }.index_with { |id| parts.fetch(id) }
  end

  def self.encode(parts, section_data)
    order = part_choices(section_data)&.keys || parts.keys
    PREFIX + JSON.generate(order.select { |id| parts.key?(id) }.index_with { |id| parts.fetch(id) })
  end

  def self.parse(json)
    parsed = JSON.parse(json)
    parsed.transform_values { |answer| UserText.normalize(answer) } if parsed.is_a?(Hash) && parsed.values.all?(String)
  rescue JSON::ParserError
    nil
  end
  private_class_method :parse

  def self.steps(section_data)
    parts = section_data.is_a?(Hash) ? section_data["parts"] : nil
    parts if parts.is_a?(Array) && parts.any? && parts.all? { |part| part.is_a?(Hash) && part["id"].is_a?(String) }
  end

  def self.options(part) = part["options"].is_a?(Array) ? part["options"].select { |option| option.is_a?(Hash) } : nil

  # Each part id maps to its option ids, or to nil for a part answered in writing.
  def self.part_choices(section_data)
    steps(section_data)&.to_h { |part| [ part["id"], options(part)&.filter_map { |option| option["id"] } ] }
  end
  private_class_method :part_choices

  def self.fits?(known, id, answer)
    return false unless known.key?(id)

    choices = known.fetch(id)
    choices.nil? || answer.strip.empty? || choices.include?(answer)
  end
  private_class_method :fits?
end
