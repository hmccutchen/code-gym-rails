class FindingTargetGrade
  RESULT = "target_result"
  IDENTITY = %w[finding_key criterion criterion_version].freeze
  QUOTES = %w[artifact_quote answer_quote].freeze
  OUTCOMES = %w[addressed missed insufficient_evidence].freeze
  MAX_ANSWER_QUOTE = 300

  attr_reader :criterion, :target

  def self.for(user:, exercise:, response:, section:, target:)
    return unless response.user_id == user.id && exercise.user_id == user.id && response.daily_exercise_id == exercise.id
    return unless response.submitted? && response.reviewing?

    saved = user.daily_responses.submitted.preload(:daily_exercise).find_by(id: response.id, daily_exercise_id: exercise.id, reviewing_since: response.reviewing_since)
    return unless saved && !saved.section_reviewed?(section) && saved.section_data(section) == exercise.problem_set[section]
    return unless saved.answer_for(section) == response.answer_for(section)

    bound(saved, section, target)
  end

  def self.verified_result(response, section, target, source)
    raw = response.ai_review&.dig(section, RESULT)
    return unless raw.is_a?(Hash) && response.assessed_adaptation_sections.include?(section)

    grader = bound(response, section, target, source: source)
    canonical = grader&.read(raw.slice(*IDENTITY, *QUOTES, "outcome"))
    raw if canonical && canonical.eql?(raw)
  end

  def self.bound(response, section, target, source: nil)
    return unless target.is_a?(Hash) && target["user_id"].eql?(response.user_id) && target["section_key"] == section
    return unless response.user_id == response.daily_exercise.user_id && response.section_keys.include?(section) && response.answered?(section)

    source ||= source_for(response, section, target)
    return unless source && source.user_id == response.user_id && source.section_key == section
    return unless source.bucket == ConceptBucket.for(section, response.daily_exercise.language) && response.mastery_tag(section) == [ source.bucket, source.concept ]

    for_artifact(source: source, target: target, data: response.section_data(section), answer: response.answer_for(section), response_id: response.id)
  end

  def self.for_artifact(source:, target:, data:, answer:, response_id: nil)
    return unless answer.is_a?(String)

    criterion = criterion_for_artifact(source: source, target: target, data: data)
    new(target, criterion, answer, response_id) if criterion
  end

  def self.criterion_for_artifact(source:, target:, data:)
    return unless target.is_a?(Hash) && data.is_a?(Hash) && source

    criterion = FindingCriterion.find(source.criterion, version: source.criterion_version)
    return unless criterion && criterion.kind == source.section_key && criterion.concept == source.concept && data["concept"] == criterion.concept
    return unless FindingJudgment.anchored?(data, criterion, target["artifact_quote"])
    return unless FindingJudgment.target_for(source, data, target["artifact_quote"]).eql?(target)

    criterion
  end

  def self.source_for(response, section, target)
    return unless target["source_response_id"].is_a?(Integer)

    prior = response.user.daily_responses.submitted.where(date: ...response.date).find_by(id: target["source_response_id"])
    FindingSource.as_graded(prior, section) if prior
  end
  private_class_method :bound, :source_for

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
    return unless verdict(raw)

    target.except("artifact_quote").merge(raw, "response_id" => @response_id, "answer_digest" => Digest::SHA256.hexdigest(@answer))
  end

  def verdict(raw)
    return unless raw.is_a?(Hash) && OUTCOMES.include?(raw["outcome"])
    return unless raw.slice(*IDENTITY).eql?(target.slice(*IDENTITY))

    expected = IDENTITY + %w[outcome]
    if raw["outcome"] != "insufficient_evidence"
      return unless raw["artifact_quote"] == target["artifact_quote"] && answer_anchor?(raw["answer_quote"])
      expected += QUOTES
    end
    return unless raw.size == expected.size && (expected - raw.keys).empty?

    raw.slice("outcome", *QUOTES)
  end

  private

  def answer_anchor?(quote)
    quote.is_a?(String) && quote.strip == quote && quote.match?(/[[:alnum:]]/) && quote.length.between?(8, MAX_ANSWER_QUOTE) &&
      @answer.include?(quote) && @answer.index(quote) == @answer.rindex(quote)
  end
end
