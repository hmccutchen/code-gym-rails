class RecallQuestionPrompt
  PURPOSE_LINES = {
    "reinforcement" => "The engineer missed a point about this concept in an earlier review. Ask about that point.",
    "retention" => "The engineer practised this concept some time ago. Check that they still remember its core idea."
  }.freeze

  SYSTEM = <<~PROMPT.chomp
    You are writing one multiple-choice recall question for an engineer. It is a short, optional check on a concept they practised on an earlier day, shown beside today's exercise.

    Rules for the question:
    - Ask about the concept itself, in general terms. The question must make sense on its own, with no code from any exercise.
    - Exactly one answer is correct. Write #{RecallQuestionIngest::DISTRACTORS.min} or #{RecallQuestionIngest::DISTRACTORS.max} wrong answers that someone who half-remembers the concept could pick, and that someone who knows it would rule out.
    - Never put the correct answer's wording in the question.
    - Today's exercise is shown below so you can stay away from it. The question, the answers and the explanation must not quote it, describe it, or help solve any part of it.
    - The question is at most #{RecallGeneratedQuestion::STEM_LIMIT} characters, each answer at most #{RecallGeneratedQuestion::CHOICE_LIMIT}, and the explanation at most #{RecallGeneratedQuestion::EXPLANATION_LIMIT}.
    - The explanation says in one or two sentences why the correct answer is right.

    #{PromptStandards::PLAIN_LANGUAGE_STANDARD}

    Return a single JSON object and nothing else:
    {"stem": "the question", "correct_answer": "the correct answer", "distractors": ["a wrong answer", "another wrong answer"], "explanation": "why the correct answer is right"}
  PROMPT

  def self.generate(concept:, purpose:, criterion:, coach:, sections:)
    { system: SYSTEM, prompt: <<~PROMPT }
      The concept: #{concept}
      The engineer works in #{coach}.
      #{PURPOSE_LINES.fetch(purpose)}#{"\nThe point they missed: #{criterion}" if criterion}

      Today's exercise, which the question must stay away from:
      #{exercise_text(sections)}
    PROMPT
  end

  def self.exercise_text(sections)
    sections.map { |key, section| %(The "#{key}" section:\n#{SectionContext.render(section)}) }.join("\n\n")
  end
end
