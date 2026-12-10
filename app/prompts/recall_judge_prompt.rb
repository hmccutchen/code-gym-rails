class RecallJudgePrompt
  SYSTEM = <<~PROMPT.chomp
    You are checking one multiple-choice recall question before an engineer sees it. You are not told which answer is correct.

    Answer the question yourself: set "choice_id" to the id of the one answer you think is correct.
    Set "ambiguous" to true when more than one answer could be defended as correct, when no answer is correct, or when the question is unclear.
    Set "hints_at_exercise" to true when the question, any answer or the wording would help solve today's exercise below, quotes it, describes it or gives away part of what it asks the engineer to find.

    Reply with only the JSON verdict, with no text before or after it.
  PROMPT

  def self.generate(stem:, choices:, sections:)
    { response_schema: RecallJudgment.schema, system: SYSTEM, prompt: <<~PROMPT }
      The question: #{stem}

      The answers:
      #{choices.map { |choice| "#{choice.fetch("id")}) #{choice.fetch("text")}" }.join("\n")}

      Today's exercise:
      #{RecallQuestionPrompt.exercise_text(sections)}
    PROMPT
  end
end
