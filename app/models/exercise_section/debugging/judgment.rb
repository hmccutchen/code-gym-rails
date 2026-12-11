# Design notes: docs/code-notes/app/models/exercise_section/debugging/judgment.md
module ExerciseSection::Debugging::Judgment
  STATUSES = %w[keep reject].freeze
  MAX_TEXT_LENGTH = 600
  TEXT = { "type" => "string" }.freeze

  DEFECTS = {
    "incoherent_chain" => "reasoning_failure",
    "no_plausible_alternative" => "reasoning_failure",
    "unsolvable" => "underdetermined",
    "evidence_out_of_order" => "reasoning_failure",
    "stage_one_leaks_cause" => "reasoning_failure",
    "underdetermined" => "underdetermined"
  }.freeze

  def self.schema
    VerdictSchema.one_per_status(STATUSES) { |status| shape(status) }
  end

  def self.parse(raw, section:)
    raise JudgeVerdict::Invalid, "invalid Debugging verdict status" unless raw.is_a?(Hash) && STATUSES.include?(raw["status"])

    status = raw.fetch("status")
    required = [ "status", *shape(status).keys ]
    raise JudgeVerdict::Invalid, "invalid Debugging verdict fields" unless raw.keys.sort == required.sort
    raise JudgeVerdict::Invalid, "invalid Debugging verdict reason" unless short_text?(raw["reason"])
    return JudgeVerdict.new(status: :keep, reason: raw["reason"]) if status == "keep"

    defect = raw["defect"]
    raise JudgeVerdict::Invalid, "invalid Debugging rejection" unless DEFECTS.key?(defect) && short_text?(raw["evidence"])

    JudgeVerdict.new(status: :reject, principle: DEFECTS.fetch(defect), retry_cause: "#{ExerciseSection::Debugging.key}.#{defect}",
                     evidence: raw["evidence"], reason: raw["reason"])
  end

  def self.matches_key?(_section, verdict) = verdict.status == :keep

  def self.valid_edit?(_fields) = false

  def self.shape(status)
    return { "reason" => TEXT } if status == "keep"

    { "defect" => TEXT.merge("enum" => DEFECTS.keys), "evidence" => TEXT, "reason" => TEXT }
  end

  def self.short_text?(value) = value.is_a?(String) && value.strip.present? && value.length <= MAX_TEXT_LENGTH

  private_class_method :shape, :short_text?
end
