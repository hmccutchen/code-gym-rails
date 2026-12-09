class ImmediateFindingPrompt
  def self.render(plan, language:, cause: nil)
    kind = plan.kind
    criterion = plan.finding.criterion
    fields = (plan.fields + [ "concept" ]).index_with("string")
    retry_reason = GenerationPrompt::RetryReasons.line(cause)
    <<~PROMPT
      Write a fresh #{LanguagePrompts.for(language).fetch(:label)} #{kind.key} application taking two to five minutes.
      Ask one focused question requiring this reasoning: #{criterion.description}
      The learner must use the supplied facts and show their reasoning or implementation. Change the situation,
      constraints or code path. Keep all hints, solutions, and the criterion name out of the public exercise.
      Put the evidence needed to answer in #{criterion.artifact_field}. Use title and scenario only if helpful.
      Pitched at: #{plan.rung}#{' (locked)' if plan.difficulty.locked?(kind)}.
      Level meaning: #{kind.difficulty_definition(rung: plan.rung, mode: plan.code_review_mode)}
      The exact private concept is #{criterion.concept}.
      #{retry_reason && "The previous draft was rejected because #{retry_reason}"}
      Return JSON using this shape: #{JSON.generate(kind.key => fields)}.
    PROMPT
  end
end
