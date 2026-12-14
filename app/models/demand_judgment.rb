class DemandJudgment
  FIELD = "demand_judgments"
  VERSION = 1
  STATUSES = %w[matches below above uncertain].freeze
  FIELDS = %w[status artifact_quote reason].freeze

  def self.supported?(kind, section)
    kind == ExerciseSection::CodeReview && section.is_a?(Hash) && kind.finding_artifact?(section)
  end

  def self.read(raw, kind:, section:, rung:)
    return unless supported?(kind, section) && KindDifficulty::LEVELS.include?(rung)
    return unless raw.is_a?(Hash) && raw.keys.sort == FIELDS.sort && STATUSES.include?(raw["status"])
    return unless text?(raw["reason"], 600)

    quote = raw["artifact_quote"]
    return unless raw["status"] == "uncertain" ? quote == "" : anchored?(section, quote)

    raw.merge("mode" => "application_code", "version" => VERSION, "rung" => rung, "definition" => definition(kind, section, rung), "artifact_digest" => digest(kind, section))
  end

  def self.verified(saved, kind:, section:, rung:)
    return unless saved.is_a?(Hash)

    expected = read(saved.slice(*FIELDS), kind: kind, section: section, rung: rung)
    saved if expected && saved == expected
  end

  def self.entries(notes)
    value = notes[FIELD] if notes.is_a?(Hash)
    value.is_a?(Hash) ? value : {}
  end

  def self.schema
    VerdictSchema.closed_object({ "status" => { "type" => "string", "enum" => STATUSES },
      "artifact_quote" => { "type" => "string" }, "reason" => { "type" => "string" } })
  end

  def self.definition(kind, section, rung) = kind.difficulty_definition(rung: rung, section: section).to_s
  def self.digest(kind, section)
    public_task = ExerciseSection.section_without_answer_keys(section).except(*ProblemSetIngest::SERVER_STAMPS, *kind.judge_hidden_fields)
    FindingCriterion.digest(public_task)
  end

  def self.text?(value, limit)
    value.is_a?(String) && value.strip == value && value.match?(/[[:alnum:]]/) && value.length.between?(8, limit)
  end

  def self.anchored?(section, quote)
    text?(quote, 300) && %w[snippet scenario question].any? do |field|
      value = section[field]
      value.is_a?(String) && value.include?(quote) && value.index(quote) == value.rindex(quote)
    end
  end
  private_class_method :definition, :digest, :text?, :anchored?
end
