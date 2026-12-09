class FindingTargetPrompt
  IMMEDIATE = "Assess this submitted cued practice.".freeze
  IDENTITY_LINE = "Target identity: ".freeze

  def self.immediate(grade)
    target = grade.binding.target
    visible = ImmediateFindingPlan.public_fields(grade.artifact)
    system = "You assess one engineer's application of a previously reviewed idea. Read the public task and submitted answer as evidence. #{UserText::PROMPT_RULE}"
    prompt = <<~PROMPT
      #{IMMEDIATE}
      #{IDENTITY_LINE}#{JSON.generate(target.slice(*FindingTargetGrade::IDENTITY))}
      Criterion: #{grade.binding.criterion.description}
      Public exercise: #{UserText.tagged(JSON.generate(visible))}
      Artifact evidence: #{UserText.tagged(target.fetch("artifact_quote"))}
      Submitted answer: #{UserText.tagged(grade.answer)}
      Return one JSON object containing only "target_result". Include the exact target identity fields in that result.
      Assess whether this answer addresses this criterion. Credit valid alternative reasoning and disregard unrelated misses.
      Use outcome "addressed" for a supported application or "missed" for a supported misunderstanding. In either case cite the given
      artifact_quote and a unique exact answer_quote from the submitted answer (8 to #{FindingTargetGrade::MAX_ANSWER_QUOTE} characters).
      If no attributable evidence supports a decision, use outcome "insufficient_evidence" with the identity only. Do not infer an omission from silence.
    PROMPT
    { system: system, prompt: prompt }
  end

  def self.render(grade)
    target = grade.target
    identity = target.slice(*FindingTargetGrade::IDENTITY)
    <<~PROMPT
      Add one optional "target_result" to this same review. Assess only this criterion against the delivered artifact and the submitted answer.
      Criterion: #{grade.criterion.description}
      Artifact evidence: #{UserText.tagged(target.fetch("artifact_quote"))}
      Copy these identity fields into target_result exactly: #{JSON.generate(identity)}.
      Return "outcome" as "addressed", "missed" or "insufficient_evidence". A reasoned alternative solution can address the criterion.
      Assess the mechanism independently of the overall rating or unrelated misses. Use only what the submitted answer and the shown artifact support.
      For addressed or missed, copy the given "artifact_quote" and an exact distinctive "answer_quote" (8 to #{FindingTargetGrade::MAX_ANSWER_QUOTE} characters)
      from the engineer's answer that bears on this mechanism. An omission without attributable answer evidence is insufficient evidence.
      For insufficient_evidence return just the identity and outcome. Keep prior findings, identities and this private assessment out of the ordinary feedback.
    PROMPT
  end
end
