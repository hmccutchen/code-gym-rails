# Its review carries no improved_code: a design decision has no single corrected form.
class ExerciseSection::Architecture < ExerciseSection
  RUNG_GUIDANCE = {
    "junior" => "Choose among viable options using explicit tradeoffs against all stated constraints.",
    "mid_level" => "Choose among viable options; infer the tradeoffs from the stated constraints.",
    "senior" => "Explain how the stated constraints interact when weighing viable options and making a defensible choice.",
    "principal_engineer" => "Weigh system-wide costs on both sides of viable options against the same short set of stated constraints."
  }.freeze

  # Fallback only — see ExerciseSection::Pattern::DEFAULT_SCAFFOLD.
  DEFAULT_SCAFFOLD = [
    "Which option, and why:",
    "Tradeoffs you considered:"
  ].freeze

  def self.family = ExerciseSection::Families::SYSTEM_DESIGN

  def self.recall_context?(section)
    section.is_a?(Hash) && usable_text?(section["question"]) && usable_text?(section["scenario"]) &&
      section["options"].is_a?(Array) && (2..3).cover?(section["options"].size) && section["options"].all? { |option| usable_text?(option) }
  end

  def self.default_scaffold
    DEFAULT_SCAFFOLD
  end

  def self.vocabulary_key
    :architecture
  end

  def self.improved_code?
    false
  end

  def self.judge_task
    "Choose between the presented options and justify the choice against their tradeoffs."
  end

  def self.generation_guidance(vocabulary:, label:, **)
    <<~GUIDANCE.chomp
      - The "#{key}" section is an ARCHITECTURE decision, not a coding task. Present 2-3 viable options and ask for a decision plus justification. Its reference must center on tradeoffs (plural).
      - Keep the architecture scenario SHORT: 2-3 sentences, ~50 words maximum, and exactly 2-3 concrete constraints total. Usually the observable symptom plus one hard technical constraint is enough — pick only the constraints the decision actually turns on, and leave the rest out. Do NOT stack scale figures, team size, infrastructure detail, budget, and timeline into one scenario.
      - Short does not mean vague: name real numbers and real systems for the 2-3 constraints you do include. Fewer constraints, not fuzzier ones.
      - The architecture question itself is one sentence — do not restate the scenario in it.
      - Choose the architecture section's concept from this SEPARATE vocabulary, exactly one: #{vocabulary.join(", ")}
      - The architecture reference's "diagram" shows the STRUCTURE the decision is about — the services, data stores, and flows in tension — not a flowchart of how to decide.
    GUIDANCE
  end

  def self.schema_fragment(label:, **)
    <<~SCHEMA.chomp
      "architecture": {
          "title":     "string — short name for the decision",
          "scenario":  "string — 2-3 sentences, ~50 words max. Exactly 2-3 concrete constraints total, no more",
          "question":  "string — ONE sentence asking for a decision + justification",
          "options":   ["string — a viable approach", "string — another viable approach", "string — an optional third approach (omit for 2)"],
          "answer_scaffold": ["string — a labelled part of a complete answer to THIS decision", "string — another part"],
          "teaching_note": "string — 1-2 sentence hint toward HOW to reason, never the answer",
          "concept": "string — exactly one concept from the architecture vocabulary",
          "reference": {
            "tagline":     "string — bold one-liner",
            "explanation": "string — 2-3 sentences",
            "tradeoffs":   ["string — a tradeoff", "string — a tradeoff", "string — a tradeoff"],
            "senior_lens": "string — how a senior frames the decision",
            "diagram":     "string — Mermaid source visualizing the decision, or an empty string if no diagram would help"
          }
        }
    SCHEMA
  end

  # The options must be here for the grader to weigh alternatives; omitted when blank.
  def self.review_context(section:, answer:, rating:)
    [
      "Architecture decision (#{section["title"]}): #{section["question"]}",
      "Scenario/constraints: #{section["scenario"]}",
      ("Options offered: #{Array(section["options"]).join(' | ')}" if section["options"].present?),
      answer_lines(answer, rating)
    ].compact.join("\n")
  end

  def self.grading_note(section:, answer:)
    "Main point: a decision that addresses the constraints the scenario states.\n" \
    "Essential pieces: the tradeoffs between the options, weighed rather than asserted, and each constraint the scenario actually states (such as scale, team, reliability or tech debt); a constraint it never mentions is not a miss. " \
    "There is no single correct option, so a different defensible choice with sound reasoning is not a miss. " \
    "Considering alternatives the question did not list is the kind of addition the rubric credits beyond solid."
  end

  def self.miss_reason
    "which constraint the scenario states that the decision or its reasoning leaves unaddressed, and what could happen to this system because of it. " \
      "There is no single correct option, so never give 'it didn't pick option X' as the reason"
  end
end
