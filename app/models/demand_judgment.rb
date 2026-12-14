class DemandJudgment
  FIELD = "demand_judgments"
  VERSION = 1
  CAPTURED_VERSION = 2
  MODES_FIELD = "demand_modes"
  STATUSES = %w[matches below above uncertain].freeze
  FIELDS = %w[status artifact_quote reason].freeze
  MIN_TEXT_LENGTH = 8
  MAX_QUOTE_LENGTH = 300
  MAX_REASON_LENGTH = 600

  def self.supported?(kind, section, mode: :application_code)
    kind.demand_supported?(section, mode: mode)
  end

  def self.from_pass(kind:, verdict:, matched:)
    return if verdict.is_a?(String) || verdict.status != :keep
    return if kind.judge_solve_options && matched != true

    verdict.demand_judgment
  end

  def self.read(raw, kind:, section:, rung:, mode: nil)
    return unless supported?(kind, section, mode: mode || :application_code) && KindDifficulty::LEVELS.include?(rung)
    return unless raw.is_a?(Hash) && raw.keys.sort == FIELDS.sort && STATUSES.include?(raw["status"])
    return unless text?(raw["reason"], MAX_REASON_LENGTH)

    quote = raw["artifact_quote"]
    return unless raw["status"] == "uncertain" ? quote == "" : anchored?(kind, section, quote)

    raw.merge("mode" => (mode || :application_code).to_s, "version" => (mode ? CAPTURED_VERSION : VERSION), "rung" => rung, "definition" => definition(kind, section, rung, mode), "artifact_digest" => digest(kind, section))
  end

  def self.verified(saved, kind:, section:, rung:, notes: nil)
    return unless saved.is_a?(Hash)

    return if saved["version"] == VERSION && modes(notes).key?(kind.key)

    mode = modes(notes)[kind.key] if saved["version"] == CAPTURED_VERSION
    return if saved["version"] == CAPTURED_VERSION && (!mode.is_a?(String) || !supported?(kind, section, mode: mode))

    expected = read(saved.slice(*FIELDS), kind: kind, section: section, rung: rung, mode: mode)
    saved if expected && saved == expected
  end

  def self.entries(notes)
    value = notes[FIELD] if notes.is_a?(Hash)
    value.is_a?(Hash) ? value : {}
  end

  def self.modes(notes)
    value = notes[MODES_FIELD] if notes.is_a?(Hash)
    value.is_a?(Hash) ? value : {}
  end

  def self.schema
    VerdictSchema.closed_object({ "status" => { "type" => "string", "enum" => STATUSES },
      "artifact_quote" => { "type" => "string" }, "reason" => { "type" => "string" } })
  end

  def self.definition(kind, section, rung, mode) = kind.difficulty_definition(rung: rung, section: section, mode: mode&.to_sym).to_s
  def self.digest(kind, section)
    FindingCriterion.digest(kind.judge_visible(section))
  end

  def self.text?(value, limit)
    value.is_a?(String) && value.strip == value && value.match?(/[[:alnum:]]/) && value.length.between?(MIN_TEXT_LENGTH, limit)
  end

  def self.anchored?(kind, section, quote)
    return false unless text?(quote, MAX_QUOTE_LENGTH)

    fields = section.values_at(*kind.demand_quote_fields).select { |value| value.is_a?(String) && value.include?(quote) }
    fields.one? && fields.first.index(quote) == fields.first.rindex(quote)
  end
  private_class_method :definition, :digest, :text?, :anchored?
end
