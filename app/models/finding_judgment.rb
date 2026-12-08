class FindingJudgment
  attr_reader :source, :criterion, :prior_artifact

  def self.for(user, source)
    response = user.daily_responses.find_by(id: source.response_id)
    current = FindingSource.for(response, source.section_key) if response
    unless current && current.user_id == user.id && current.finding_key == source.finding_key
      raise ArgumentError, "Finding evidence is no longer eligible"
    end

    new(current, prior_section: response.section_data(current.section_key))
  end

  def initialize(source, prior_section:)
    @source = source
    @criterion = FindingCriterion.find(source.criterion, version: source.criterion_version)
    raise ArgumentError, "Unsupported finding criterion" unless @criterion && @criterion.kind == source.section_key && @criterion.concept == source.concept
    raise ArgumentError, "Invalid finding source anchor" unless self.class.anchored?(prior_section, @criterion, source.artifact_quote)

    @prior_artifact = prior_section.fetch(@criterion.artifact_field).dup.freeze
  end

  def validate_plan!(plan, language:, files:)
    kind = ExerciseSection.for(criterion.kind)
    hosts = DayHosts.new(language, mode: plan.code_review_mode, gotcha: plan.code_review_gotcha, featured_concept: plan.featured_concept)
    assignment = plan.assignments[kind.key]
    return if plan.kinds == [ kind ] && hosts.can_tag?(kind, criterion.concept, source.bucket) &&
      (!assignment || assignment[:concept] == criterion.concept) && kind.finding_host?(plan, files: files)

    raise ArgumentError, "The plan cannot host this finding"
  end

  def matches?(section, verdict)
    verdict.status == :keep && verdict.finding_criterion == criterion.id && section["concept"] == criterion.concept &&
      self.class.anchored?(section, criterion, verdict.finding_quote) && fresh?(section)
  end

  def sidecar(section, quote)
    { "user_id" => source.user_id, "source_response_id" => source.response_id, "source_section_key" => source.section_key,
      "finding_key" => source.finding_key, "criterion" => criterion.id, "criterion_version" => source.criterion_version,
      "section_key" => criterion.kind, "artifact_quote" => quote, "artifact_digest" => self.class.digest(section) }
  end

  def self.anchored?(section, criterion, quote) = FindingCriterion.anchored?(section, criterion, quote)

  def self.parse(raw, section)
    raise JudgeVerdict::Invalid, "Invalid finding judgment" unless raw.is_a?(Hash)
    return JudgeVerdict.new(status: :reject, principle: "scope_mismatch") if raw == { "status" => "reject" }

    entry = FindingCriterion.find(raw["criterion"], version: FindingCriterion::VERSION)
    unless raw.keys.sort == %w[artifact_quote criterion status] && raw["status"] == "keep" && anchored?(section, entry, raw["artifact_quote"])
      raise JudgeVerdict::Invalid, "Invalid finding judgment"
    end

    JudgeVerdict.new(status: :keep, finding_criterion: entry.id, finding_quote: raw.fetch("artifact_quote"))
  end

  def self.digest(section) = FindingCriterion.digest(section)

  private

  def fresh?(section)
    prior = source.artifact_quote.squish
    artifact = section.fetch(criterion.artifact_field)
    !artifact.squish.include?(prior) && artifact_shape(artifact) != artifact_shape(prior_artifact)
  end

  def artifact_shape(text)
    text.gsub(/\b[[:alpha:]_]\w*\b/, "identifier").gsub(/\d+/, "number").gsub(/\s+/, "")
  end
end
