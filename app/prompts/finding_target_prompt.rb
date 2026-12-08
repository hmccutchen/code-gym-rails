class FindingTargetPrompt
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
