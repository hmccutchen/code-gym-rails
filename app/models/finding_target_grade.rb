class FindingTargetGrade
  RESULT = "target_result"
  IDENTITY = %w[finding_key criterion criterion_version].freeze
  QUOTES = %w[artifact_quote answer_quote].freeze
  FIELDS = (IDENTITY + %w[user_id source_response_id source_section_key section_key artifact_quote artifact_digest]).freeze
  OUTCOMES = %w[addressed missed insufficient_evidence].freeze
  MAX_ANSWER_QUOTE = 300

  attr_reader :criterion, :target

  def self.for(user:, exercise:, response:, section:, target:)
    return unless target.is_a?(Hash) && target.size == FIELDS.size && (FIELDS - target.keys).empty?
    return unless target["user_id"].eql?(user.id) && target["section_key"] == section && target["criterion_version"].is_a?(Integer)
    return unless response.user_id == user.id && exercise.user_id == user.id && response.daily_exercise_id == exercise.id
    return unless response.submitted? && response.reviewing?

    criterion = FindingCriterion.find(target["criterion"], version: target["criterion_version"])
    return unless criterion && criterion.kind == section

    frozen_response = user.daily_responses.submitted.preload(:daily_exercise).find_by(
      id: response.id, daily_exercise_id: exercise.id, reviewing_since: response.reviewing_since)
    return unless frozen_response && frozen_response.daily_exercise.user_id == user.id && !frozen_response.section_reviewed?(section)
    return unless frozen_response.daily_exercise.active_section_keys.include?(section) && frozen_response.answered?(section)

    return unless frozen_response.mastery_tag(section) == [ ConceptBucket.for(section, exercise.language), criterion.concept ]

    data = frozen_response.section_data(section)
    return unless data.is_a?(Hash) && data["concept"] == criterion.concept
    answer = frozen_response.answer_for(section)
    return unless data == exercise.problem_set[section] && answer.is_a?(String) && answer == response.answer_for(section)
    return unless FindingJudgment.digest(data) == target["artifact_digest"] && FindingJudgment.anchored?(data, criterion, target["artifact_quote"])
    return unless source_matches?(user, frozen_response, criterion, target)

    new(target, criterion, answer, frozen_response.id)
  end

  def self.source_matches?(user, response, criterion, target)
    return false unless target["source_response_id"].is_a?(Integer) && target["source_section_key"] == criterion.kind

    source = user.daily_responses.submitted.where(date: ...response.date).find_by(id: target["source_response_id"])
    finding = FindingSource.for(source, target["source_section_key"]) if source
    finding && finding.finding_key == target["finding_key"] && finding.criterion == target["criterion"] &&
      finding.criterion_version.eql?(target["criterion_version"]) && finding.concept == criterion.concept &&
      finding.bucket == ConceptBucket.for(criterion.kind, response.daily_exercise.language)
  end
  private_class_method :source_matches?

  def self.apply(review, target)
    ordinary = review.except(RESULT)
    return ordinary unless target && ConceptMastery::AI_RATING_RANK.key?(review["rating"]) && review["ungradable"] != true

    result = target.read(review[RESULT])
    result ? ordinary.merge(RESULT => result) : ordinary
  end

  def initialize(target, criterion, answer, response_id)
    @target, @criterion, @answer, @response_id = target.deep_dup, criterion, answer.dup, response_id
  end
  private_class_method :new

  def read(raw)
    return unless raw.is_a?(Hash) && OUTCOMES.include?(raw["outcome"])
    return unless raw.slice(*IDENTITY).eql?(target.slice(*IDENTITY))

    expected = IDENTITY + %w[outcome]
    if raw["outcome"] != "insufficient_evidence"
      return unless raw["artifact_quote"] == target["artifact_quote"] && answer_anchor?(raw["answer_quote"])
      expected += QUOTES
    end
    return unless raw.size == expected.size && (expected - raw.keys).empty?

    target.except("artifact_quote").merge(raw, "response_id" => @response_id, "answer_digest" => Digest::SHA256.hexdigest(@answer))
  end

  private

  def answer_anchor?(quote)
    quote.is_a?(String) && quote.strip == quote && quote.match?(/[[:alnum:]]/) && quote.length.between?(8, MAX_ANSWER_QUOTE) &&
      @answer.include?(quote) && @answer.index(quote) == @answer.rindex(quote)
  end
end
