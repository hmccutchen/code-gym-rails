class FindingSource::InputMutation
  OPERATIONS = %i[sort! reverse! uniq!].freeze
  REQUIREMENT = /(?:\A|(?<=[.!?])\s+)(?<requirement>(?:Do not (?:change|modify|mutate) the (?:input|original) array|Return a (?:sorted|reversed|deduplicated) copy without (?:changing|modifying|mutating) the (?:input|original) array)\.)(?:\s|\z)/i

  def self.citation(entry:, data:, answer:, language:)
    return unless language == "ruby_rails" && answer.is_a?(String) && answer.length <= UserText::MAX_ANSWER_LENGTH

    criterion = FindingCriterion.find("mutating_caller_input", version: FindingCriterion::VERSION)
    return unless criterion && data["concept"] == criterion.concept

    question = data[criterion.artifact_field]
    return unless question.is_a?(String) && question.size <= FindingCriterion::MAX_ARTIFACT

    requirement = question.match(REQUIREMENT)&.[](:requirement)
    return unless FindingCriterion.anchored?(data, criterion, requirement)

    call = mutation(answer)
    return unless call && call.size.between?(8, FindingSource::MAX_QUOTE) && answer.index(call) == answer.rindex(call)
    return unless reports_mutation?(entry.text, call)

    { "essential_index" => entry.index, "criterion" => criterion.id, "criterion_version" => FindingCriterion::VERSION,
      "artifact_quote" => requirement, "answer_quote" => call }
  end

  def self.mutation(answer)
    parsed = Prism.parse(answer)
    return unless parsed.success? && parsed.value.statements.body.one?

    method = parsed.value.statements.body.first
    return unless method.is_a?(Prism::DefNode) && !method.receiver && method.parameters&.compact_child_nodes&.one?
    input = method.parameters.requireds.first
    return unless input.is_a?(Prism::RequiredParameterNode) && method.body.is_a?(Prism::StatementsNode) && method.body.body.one?

    call = method.body.body.first
    return unless call.is_a?(Prism::CallNode) && OPERATIONS.include?(call.name) && !call.block && !call.arguments &&
      call.receiver.is_a?(Prism::LocalVariableReadNode) && call.receiver.name == input.name && !call.safe_navigation?

    call.location.slice
  end
  private_class_method :mutation

  def self.reports_mutation?(text, call)
    text.match?(/\A(?:Calling |Using |The call to )?`#{Regexp.escape(call)}` (?:mutates|changes|modifies|sorts|reverses) the (?:original|input|caller's) array(?: in place)?\.\z/i)
  end
  private_class_method :reports_mutation?
end
