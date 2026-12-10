class RecallJudgment
  FIELDS = %w[choice_id ambiguous hints_at_exercise].freeze

  def self.schema
    VerdictSchema.closed_object({
      "choice_id" => { "type" => "string", "enum" => RecallGeneratedQuestion::CHOICE_IDS },
      "ambiguous" => { "type" => "boolean" }, "hints_at_exercise" => { "type" => "boolean" }
    })
  end

  def self.parse(raw)
    return unless raw.is_a?(Hash) && raw.keys.sort == FIELDS.sort && RecallGeneratedQuestion::CHOICE_IDS.include?(raw["choice_id"])
    return unless [ raw["ambiguous"], raw["hints_at_exercise"] ].all? { |flag| [ true, false ].include?(flag) }

    new(choice_id: raw["choice_id"], flagged: raw["ambiguous"] || raw["hints_at_exercise"])
  end

  def initialize(choice_id:, flagged:)
    @choice_id = choice_id
    @flagged = flagged
  end

  def accepts?(correct_choice_id) = !@flagged && @choice_id == correct_choice_id
end
