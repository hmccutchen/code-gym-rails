# Design notes: docs/code-notes/app/models/section_aids.md
class SectionAids
  CLIENT_AIDS = %w[hint reference].freeze
  DUCK_COUNTS = { turns: "duck_turns", cleared: "duck_cleared" }.freeze

  Section = Data.define(:recorded, :hint, :reference, :duck_turns, :duck_cleared) do
    def hint? = hint
    def reference? = reference
    def duck? = duck_turns.positive? || duck_cleared.positive?
    def no_help_recorded? = recorded && !hint? && !reference? && !duck?
  end

  def self.read(raw)
    return new({}, recorded: false) unless raw.is_a?(Hash)

    return new({}, recorded: false) unless raw["sections"].is_a?(Hash)

    new(raw["sections"].to_h { |key, entry| [ key.to_s, clean_entry(entry) ] }.reject { |_, entry| entry.empty? },
        recorded: raw["recorded"] == true)
  end

  def self.clean_entry(entry)
    return {} unless entry.is_a?(Hash)

    flags = entry.slice(*CLIENT_AIDS).select { |_, value| value == true }
    counts = entry.slice(*DUCK_COUNTS.values).select { |_, value| value.is_a?(Integer) && !value.negative? }
    flags.merge(counts)
  end
  private_class_method :clean_entry

  def initialize(sections, recorded:)
    @sections = sections.freeze
    @recorded = recorded
  end

  def merge_draft(incoming, sections:)
    merged = (incoming.is_a?(Hash) ? incoming : {}).each_with_object(@sections.deep_dup) do |(key, tokens), result|
      accepted = tokens.is_a?(Array) && sections.include?(key.to_s) ? tokens & CLIENT_AIDS : []
      result[key.to_s] = (result[key.to_s] || {}).merge(accepted.index_with(true)) if accepted.any?
    end
    self.class.new(merged, recorded: @recorded)
  end

  def record(duck_use:)
    merged = duck_use.each_with_object(@sections.deep_dup) do |(key, use), result|
      counts = DUCK_COUNTS.to_h { |name, stored| [ stored, use.fetch(name) ] }
      result[key.to_s] = (result[key.to_s] || {}).merge(counts) if counts.values.any?(&:positive?)
    end
    self.class.new(merged, recorded: true)
  end

  def section(key)
    entry = @sections.fetch(key.to_s, {})
    Section.new(recorded: @recorded, hint: entry["hint"] == true, reference: entry["reference"] == true,
                duck_turns: entry[DUCK_COUNTS[:turns]].to_i, duck_cleared: entry[DUCK_COUNTS[:cleared]].to_i)
  end

  def to_h
    return {} if @sections.empty? && !@recorded

    { "sections" => @sections.deep_dup, "recorded" => (true if @recorded) }.compact
  end
end
