# Design notes: docs/code-notes/app/models/exercise_section/code_review/pr_review/judgment.md
module ExerciseSection::CodeReview::PrReview::Judgment
  PrReview = ExerciseSection::CodeReview::PrReview
  EDIT_LIMITS = { "scenario" => PrReview::MAX_SCENARIO_LENGTH, "question" => PrReview::MAX_QUESTION_LENGTH }.freeze
  TEXT = { "type" => "string" }.freeze

  def self.schema
    VerdictSchema.one_per_status(JudgeVerdict::STATUSES) { |status| shape(status) }
  end

  def self.parse(raw, section:)
    unless raw.is_a?(Hash) && JudgeVerdict::STATUSES.include?(raw["status"])
      raise JudgeVerdict::Invalid, "invalid PR Review verdict status"
    end

    status = raw.fetch("status")
    required = [ "status", *shape(status).keys ]
    unless raw.size == required.size && required.all? { |field| raw.key?(field) }
      raise JudgeVerdict::Invalid, "invalid PR Review verdict fields"
    end

    reason = raw["reason"]
    raise JudgeVerdict::Invalid, "invalid PR Review verdict reason" unless PrReview.short_line?(reason, PrReview::MAX_REASON_LENGTH)

    attributes = status == "reject" ? rejection(raw) : assessment(raw, section)
    attributes.merge!(edit(raw)) if status == "edit"
    JudgeVerdict.new(status: status.to_sym, reason: reason, **attributes)
  end

  def self.matches_key?(section, verdict)
    key = PlantedKey.read(section)
    return false unless PrReview.valid_key?(section, target: verdict.review_case)

    blind = PrReview.evidence_locations(verdict.evidence, section: section)
    return false unless blind

    requirement = PrReview.behavior_requirement(verdict.behavior, section: section, review_case: verdict.review_case)
    return false unless requirement && requirement == PrReview.behavior_requirement(key["behavior"], section: section, review_case: verdict.review_case)

    verdict.review_case == "acceptable" || blind.intersect?(PrReview.evidence_locations(key["evidence"], section: section))
  end

  def self.valid_edit?(fields)
    fields.is_a?(Hash) && fields.any? && fields.all? do |field, text|
      limit = EDIT_LIMITS[field]
      limit && PrReview.short_line?(text, limit)
    end
  end

  def self.shape(status)
    if status == "reject"
      return { "principle" => enumeration(JudgeVerdict::PRINCIPLES), "evidence" => TEXT, "reason" => TEXT }
    end

    line = VerdictSchema.closed_object({ "path" => TEXT, "quote" => TEXT })
    behavior = VerdictSchema.closed_object({ "requirement" => { "type" => "integer" }, "expected" => TEXT, "observed" => TEXT })
    assessment = { "case" => enumeration(PrReview::CASES), "evidence" => { "type" => "array", "items" => line },
      "reason" => TEXT, "behavior" => behavior }
    return assessment if status == "keep"

    issue = VerdictSchema.closed_object({ "type" => enumeration(JudgeVerdict::ISSUE_TYPES), "evidence" => TEXT })
    fields = VerdictSchema.closed_object(EDIT_LIMITS.keys.index_with { TEXT }, required: [])
    assessment.merge("issues" => { "type" => "array", "items" => issue }, "fields" => fields)
  end

  def self.enumeration(values) = TEXT.merge("enum" => values)

  def self.rejection(raw)
    principle, evidence = raw.values_at("principle", "evidence")
    unless JudgeVerdict::PRINCIPLES.include?(principle) && PrReview.short_line?(evidence, PrReview::MAX_REASON_LENGTH)
      raise JudgeVerdict::Invalid, "invalid PR Review rejection"
    end

    { principle: principle, evidence: evidence }
  end

  def self.assessment(raw, section)
    review_case, evidence, behavior = raw.values_at("case", "evidence", "behavior")
    failure = PrReview.assessment_failure(section, review_case: review_case, evidence: evidence, behavior: behavior)
    raise JudgeVerdict::Invalid, "invalid or ungrounded PR Review assessment (#{failure})" if failure

    { review_case: review_case, evidence: evidence, behavior: behavior }
  end

  def self.edit(raw)
    issues, fields = raw.values_at("issues", "fields")
    raise JudgeVerdict::Invalid, "invalid PR Review edit" unless valid_edit?(fields) && issues.is_a?(Array) && issues.any?

    { issues: issues.map { |issue| parse_issue(issue) }, fields: fields }
  end

  def self.parse_issue(issue)
    unless issue.is_a?(Hash) && (issue.keys - %w[type evidence]).empty? &&
      JudgeVerdict::ISSUE_TYPES.include?(issue["type"]) && PrReview.short_line?(issue["evidence"], PrReview::MAX_REASON_LENGTH)
      raise JudgeVerdict::Invalid, "invalid PR Review edit issue"
    end

    { type: issue["type"], evidence: issue["evidence"] }
  end

  private_class_method :shape, :enumeration, :rejection, :assessment, :edit, :parse_issue
end
