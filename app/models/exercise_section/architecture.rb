# Its review carries no improved_code: a design decision has no single corrected form.
class ExerciseSection::Architecture < ExerciseSection
  extend ExerciseSection::SupportModes
  extend ExerciseSection::GuidedSteps::Kind

  MAX_SHORT_TEXT_LENGTH = 240
  REFERENCE_FIELD = "reference".freeze
  CONSTRAINT_COUNT = (2..3).freeze

  # Written steps only: an architecture decision rarely has one best option to key.
  GUIDED_STEPS = ExerciseSection::GuidedSteps::Config.new(
    noun: "decision", part_count: CONSTRAINT_COUNT, other_option_count: nil,
    short_text_length: MAX_SHORT_TEXT_LENGTH, key_text_length: PlantedKey::MAX_LENGTH, choices: false,
    step_examples: "what one stated constraint requires or rules out", fit_basis: nil, miss_basis: nil
  )

  GUIDED_STEPS_LINE = %(- Write one step for each constraint the scenario states, asking what that constraint requires or rules out, ) +
    %(without walking through the options. No step says which option to pick. The synthesis is where the learner ) +
    %(weighs the options against all the constraints. Leave out "answer_scaffold".)

  DESIGN_CHECK_QUESTION = "asks whether a design meets a stated requirement".freeze
  INTENDED_TRADEOFF = "differ only in their consequences".freeze

  OPTIONS_JUDGE_LINE = "Unless the question #{DESIGN_CHECK_QUESTION}, reject as reasoning_failure when an offered option breaks a " \
    "requirement or constraint the scenario states, since the scenario then decides the choice; options that all meet them " \
    "and #{INTENDED_TRADEOFF} are the intended tradeoff.".freeze

  SCAFFOLD_SCHEMA_FIELD = %(\n    "answer_scaffold": ["string — a labelled part of a complete answer to THIS decision", "string — another part"],)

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

  def self.guided_steps = GUIDED_STEPS

  def self.addition_variants = support_variants

  def self.standing_variants = support_variants

  def self.refusal_codes = %w[parts_unusable parts_unexpected]

  def self.reject_unusable!(section, support_mode: nil, **) = reject_unusable_steps!(section, support_mode)

  def self.arrange!(section, **) = arrange_guided_steps!(section)

  def self.guided_generation_guidance = "#{super}\n#{GUIDED_STEPS_LINE}"

  def self.judge_guidance = OPTIONS_JUDGE_LINE

  def self.guided_judge_guidance(config = guided_steps) = "#{OPTIONS_JUDGE_LINE} #{super}"

  def self.reference_held_until_submitted?(section) = ExerciseSection::SupportModes.guided?(section)

  def self.reference_opens_before_answer?(section) = !reference_held_until_submitted?(section)

  def self.visible(section, through: nil, answer: nil) = without_held_reference(section, super)

  def self.judge_visible(section) = without_held_reference(section, super)

  def self.without_held_reference(section, shown) = reference_held_until_submitted?(section) ? shown.except(REFERENCE_FIELD) : shown

  def self.constraint_range = "#{CONSTRAINT_COUNT.min}-#{CONSTRAINT_COUNT.max}"

  def self.vocabulary_key
    :architecture
  end

  def self.improved_code?
    false
  end

  def self.judge_task
    "Choose between the presented options and justify the choice against their tradeoffs."
  end

  def self.generation_guidance(vocabulary:, label:, support_mode: nil, **)
    <<~GUIDANCE.chomp
      - The "#{key}" section is an ARCHITECTURE decision, not a coding task. Present 2-3 viable options and ask for a decision plus justification. Its reference must center on tradeoffs (plural).
      - Unless the "#{key}" question #{DESIGN_CHECK_QUESTION}, every option meets every requirement and constraint the scenario states, and the options #{INTENDED_TRADEOFF}, such as cost, latency, operational load or how they fail.
      - Keep the architecture scenario SHORT: 2-3 sentences, ~50 words maximum, and exactly #{constraint_range} concrete constraints total. Usually the observable symptom plus one hard technical constraint is enough — pick only the constraints the decision actually turns on, and leave the rest out. Do NOT stack scale figures, team size, infrastructure detail, budget, and timeline into one scenario.
      - Short does not mean vague: name real numbers and real systems for the #{constraint_range} constraints you do include. Fewer constraints, not fuzzier ones.
      - The architecture question itself is one sentence — do not restate the scenario in it.
      - Choose the architecture section's concept from this SEPARATE vocabulary, exactly one: #{vocabulary.join(", ")}
      - The architecture reference's "diagram" shows the STRUCTURE the decision is about — the services, data stores, and flows in tension — not a flowchart of how to decide.#{"\n#{guided_generation_guidance}" if guided_mode?(support_mode)}
    GUIDANCE
  end

  def self.schema_fragment(label:, support_mode: nil, **)
    <<~SCHEMA.chomp
      "architecture": {
          "title":     "string — short name for the decision",
          "scenario":  "string — 2-3 sentences, ~50 words max. Exactly #{constraint_range} concrete constraints total, no more",
          "question":  "string — ONE sentence asking for a decision + justification",
          "options":   ["string — a viable approach", "string — another viable approach", "string — an optional third approach (omit for 2)"],#{guided_mode?(support_mode) ? guided_schema_fields : SCAFFOLD_SCHEMA_FIELD}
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
      review_answer_lines(section, answer, rating)
    ].compact.join("\n")
  end

  def self.grading_note(section:, answer:)
    "Main point: a decision that addresses the constraints the scenario states.\n" \
    "Essential pieces: the tradeoffs between the options, weighed rather than asserted, and each constraint the scenario actually states (such as scale, team, reliability or tech debt); a constraint it never mentions is not a miss. " \
    "There is no single correct option, so a different defensible choice with sound reasoning is not a miss. " \
    "Considering alternatives the question did not list is the kind of addition the rubric credits beyond solid." \
    "#{" #{guided_grading_sentence}" if ExerciseSection::SupportModes.guided?(section)}"
  end

  def self.miss_reason
    "which constraint the scenario states that the decision or its reasoning leaves unaddressed, and what could happen to this system because of it. " \
      "There is no single correct option, so never give 'it didn't pick option X' as the reason"
  end

  private_class_method :without_held_reference
end
