# Scaffolded because a design answer has predictable parts; nothing validates against the scaffold.
class ExerciseSection::Pattern < ExerciseSection
  extend ExerciseSection::SupportModes
  extend ExerciseSection::GuidedSteps::Kind

  MAX_SHORT_TEXT_LENGTH = 240

  GUIDED_STEPS = ExerciseSection::GuidedSteps::Config.new(
    noun: "design", part_count: (3..4), other_option_count: (1..2),
    short_text_length: MAX_SHORT_TEXT_LENGTH, key_text_length: PlantedKey::MAX_LENGTH, choices: true,
    step_examples: "the roles in the structure, the calling interface, where a likely change lands, or a case worth testing",
    fit_basis: "the stated problem", miss_basis: "a caller, change or case the stated problem describes"
  )

  GUIDED_STEPS_LINE = %(- When the concept calls for one findable issue, no step names it or points at it. ) +
    %(Leave out "answer_scaffold".)

  SCAFFOLD_SCHEMA_FIELD = %(\n    "answer_scaffold": ["string — a labelled part of a complete answer to THIS question", "string — another part"],)

  RUNG_GUIDANCE = {
    "junior" => "Apply the named pattern to a direct need, with a workable structure and calling interface.",
    "mid_level" => "The pattern is named; its application and interface must be worked out from the scenario's requirements.",
    "senior" => "Adapt the named pattern's structure and interface to an interacting constraint the question states.",
    "principal_engineer" => "Weigh the costs of the boundary the named pattern introduces for the stated system; give a workable interface."
  }.freeze

  # Fallback for rows predating answer_scaffold and for a provider that omits or mangles it.
  DEFAULT_SCAFFOLD = [
    "Your approach:",
    "Interface — how would this be called:",
    "What would be easy to get wrong or worth testing:"
  ].freeze

  def self.family = ExerciseSection::Families::SYSTEM_DESIGN

  def self.default_scaffold
    DEFAULT_SCAFFOLD
  end

  def self.diagrammable?
    true
  end

  def self.duck_concept_examples? = true

  def self.guided_steps = GUIDED_STEPS

  def self.addition_variants = support_variants

  def self.standing_variants = support_variants

  def self.answer_key_fields = [ ExerciseSection::GuidedSteps::ANSWER_KEY_FIELD ]

  def self.refusal_codes = %w[parts_unusable parts_unexpected]

  def self.reject_unusable!(section, support_mode: nil, **) = reject_unusable_steps!(section, support_mode)

  def self.arrange!(section, **) = arrange_guided_steps!(section)

  def self.guided_generation_guidance = "#{super}\n#{GUIDED_STEPS_LINE}"

  def self.judge_task
    "Design an approach to the stated problem, explaining the tradeoffs the scaffold names; naming the pattern is the point."
  end

  def self.prose_fields
    %w[title why scenario question teaching_note]
  end

  def self.generation_guidance(vocabulary:, label:, support_mode: nil, **)
    <<~GUIDANCE.chomp
      - Choose the pattern concept from this vocabulary, exactly one: #{vocabulary.join(", ")}#{"\n#{guided_generation_guidance}" if guided_mode?(support_mode)}
    GUIDANCE
  end

  def self.schema_fragment(label:, support_mode: nil, **)
    <<~SCHEMA.chomp
      "pattern": {
          "title":    "string — pattern name",
          "why":      "string — one sentence on why the pattern exists",
          "question": "string — conceptual question to answer. Must be fully self-contained: never reference a code snippet, example, or \\\"the code below\\\" — none is shown for this section.",
          "scenario": "string — the concrete business-domain framing, e.g. 'inventory restocking service'",#{guided_mode?(support_mode) ? guided_schema_fields : SCAFFOLD_SCHEMA_FIELD}
          "teaching_note": "string — 1-2 sentence hint toward the key insight, never the answer",
          "concept": "string — exactly one concept from the provided vocabulary",
          "diagram": "string — Mermaid source showing the structure this scenario describes, or an empty string if no diagram would help"
        }
    SCHEMA
  end

  def self.review_context(section:, answer:, rating:)
    [
      "Pattern question (#{section["title"]}): #{section["question"]}",
      ("Scenario: #{section["scenario"]}" if section["scenario"].present?),
      review_answer_lines(section, answer, rating)
    ].compact.join("\n")
  end

  def self.grading_note(section:, answer:)
    return guided_grading_note if ExerciseSection::SupportModes.guided?(section)

    "Main point: the structure the problem calls for.\n" \
    "Essential pieces: a structure and interface that would work for the stated problem. The answer scaffold names what to cover (#{scaffold_labels(section).map { |label| label.delete_suffix(':') }.join('; ')}), whether or not the answer kept the labels; a part it leaves out is an essential gap only when the design would not work without it."
  end

  def self.guided_grading_note
    "Main point: the structure the problem calls for.\n" \
      "Essential pieces: a structure and interface that would work for the stated problem. The steps name what to cover; a step " \
      "left blank is an essential gap only when the design would not work without it. #{guided_grading_sentence}"
  end

  def self.miss_reason
    "which caller, change or case the stated problem describes that the structure as written would break. " \
      "Never give 'it isn't the named pattern' as the reason"
  end

  def self.improved_code_instruction(section:, answered:)
    structure = answered ? "the refactored structure that addresses what they missed" : "the refactored structure the problem needs"
    "#{structure} — the classes, methods, and boundaries the pattern calls for — not a one-line tweak. A pattern fix is " \
      "structural; show enough of the shape to make the structure obvious."
  end

  private_class_method :guided_grading_note
end
