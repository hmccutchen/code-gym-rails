class ExerciseSection::Challenge < ExerciseSection
  RUNG_GUIDANCE = {
    "junior" => "Write a direct implementation of the stated behavior using any supplied starter.",
    "mid_level" => "Read the requirements to derive the steps and handle the stated cases using any supplied starter.",
    "senior" => "Implement interacting requirements, preserving each stated behavior when they meet.",
    "principal_engineer" => "Implement the stated behavior while weighing its system-wide costs; no unstated production features are required."
  }.freeze

  def self.family = ExerciseSection::Families::IMPLEMENTATION

  def self.finding_host?(_plan, files:) = true

  def self.finding_artifact?(section) = section["question"].is_a?(String)

  def self.demand_mode(_plan) = :challenge

  def self.demand_quote_fields = %w[question scenario starter_code]

  def self.demand_supported?(section, mode:)
    mode.to_s == key && section.is_a?(Hash) && section["question"].is_a?(String) && section["question"].present?
  end

  def self.historical_finding_citation(**evidence) = FindingSource::InputMutation.citation(**evidence)

  def self.diagrammable?
    true
  end

  def self.titled_label?
    false
  end

  def self.judge_task
    "Implement the stated behavior using any starter code provided."
  end

  def self.judge_guidance
    <<~GUIDANCE.chomp
      Trace a possible implementation through a normal input and any material boundary case, including side effects. Check the question, scenario and any starter code together.
      Reject as reasoning_failure if contradictory requirements make the task impossible. Reject as underdetermined only when a missing rule changes which observable outcomes are defensible and cannot be inferred. Never invent that rule in an edit.
      Allow equivalent implementations that meet the stated requirements. Omitted details that do not affect correctness need no extra specification.
      Assess reasoning against the level meaning. Look for constraints that interact in the same case and costs that affect decisions. Description length and incidental complexity add no demand. A level mismatch alone is not grounds for rejection.
    GUIDANCE
  end

  # Answered in code, so the textarea gets the monospace treatment.
  def self.answer_class
    "answer code-answer"
  end

  def self.code_fields
    %w[starter_code]
  end

  def self.generation_guidance(vocabulary:, label:, **)
    <<~GUIDANCE.chomp
      - State observable behavior for typical inputs and the edge cases where a choice changes the correct result or side effects. Keep simple tasks brief. Leave the implementation open unless the learning objective requires a specific technique.
      - When the level calls for interacting constraints, give a case where they meet and say which guarantees must hold together. Make any system cost the learner must consider concrete.
      - The challenge starter_code should give enough scaffold to get started without giving away the answer.
      - Choose the challenge concept from this vocabulary, exactly one: #{vocabulary.join(", ")}
    GUIDANCE
  end

  def self.grading_note(section:, answer:)
    "Main point: code that does the task the question asks for.\n" \
    "Essential pieces: each requirement and behavior the question states. Naming, style and idiom are not essential unless the question asks for them."
  end

  def self.miss_reason
    "an input or call that the code as written would likely handle wrongly, or the requirement the question states that it leaves unmet, " \
      "traced from the question and their code"
  end

  def self.schema_fragment(label:, **)
    <<~SCHEMA.chomp
      "challenge": {
          "title":        "string",
          "question":     "string — what to implement",
          "scenario": "string — the concrete business-domain framing, e.g. 'inventory restocking service'",
          "starter_code": "string — optional skeleton (empty string if none)",
          "teaching_note": "string — 1-2 sentence hint toward the key insight, never the answer",
          "concept": "string — exactly one concept from the provided vocabulary",
          "diagram": "string — Mermaid source showing the structure this scenario describes, or an empty string if no diagram would help"
        }
    SCHEMA
  end

  # Grading without the on-screen starter code misreads correct work as incomplete; both omitted when blank.
  def self.review_context(section:, answer:, rating:)
    [
      "Coding Challenge: #{section["question"]}",
      ("Scenario: #{section["scenario"]}" if section["scenario"].present?),
      ("Starter code they were given:\n#{section["starter_code"]}" if section["starter_code"].present?),
      answer_lines(answer, rating)
    ].compact.join("\n")
  end
end
