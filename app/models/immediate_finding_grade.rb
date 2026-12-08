class ImmediateFindingGrade
  INPUTS = %w[finding_practice_id language artifact target answer status claimed_at].freeze
  attr_reader :binding, :artifact, :answer

  def self.for(user, attempt, claim:)
    return unless claim && attempt.persisted? && attempt.status == "grading" && attempt.claimed_at == claim

    saved = FindingPracticeAttempt.joins(finding_practice: :source_response)
      .preload(finding_practice: { source_response: %i[daily_exercise review_follow_up_sections] })
      .where(daily_responses: { user_id: user.id }).find_by(id: attempt.id, status: "grading", claimed_at: claim)
    return unless saved && !saved.retryable? && saved.attributes.values_at(*INPUTS).eql?(attempt.attributes.values_at(*INPUTS))

    source = saved.finding_practice.current_source
    return unless source && source.bucket == ConceptBucket.for(source.section_key, saved.language)

    binding = FindingTargetGrade.for_artifact(source: source, target: saved.target, data: saved.artifact, answer: saved.answer)
    new(binding, saved.artifact, saved.answer) if binding
  end

  def initialize(binding, artifact, answer)
    @binding, @artifact, @answer = binding, artifact, answer
  end
  private_class_method :new

  def result(reply)
    return unless reply.is_a?(Hash) && reply.keys == [ FindingTargetGrade::RESULT ]

    result = binding.verdict(reply[FindingTargetGrade::RESULT])
    result&.merge("feedback" => feedback(result.fetch("outcome")))
  end

  private

  def feedback(outcome)
    case outcome
    when "addressed" then binding.criterion.addressed_feedback
    when "missed" then binding.criterion.description
    else "This answer did not give enough evidence to assess that point. #{binding.criterion.description}"
    end
  end
end
