# Design notes: docs/code-notes/app/models/exercise_section/system_design/generation.md
module ExerciseSection::SystemDesign::Generation
  SystemDesign = ExerciseSection::SystemDesign

  MODE_GUIDANCE = {
    ExerciseSection::SupportModes::INDEPENDENT => <<~TEXT.chomp,
      - This system_design section is INDEPENDENT: the learner decides how to break the design down. Nothing they can see may name the parts to build, a data store, a queue, a pattern or an architecture. Leave out "parts" and "synthesis".
    TEXT
    ExerciseSection::SupportModes::GUIDED => SystemDesign.guided_generation_guidance
  }.freeze

  REFERENCE_DESIGN_SHARE = 0.8
  REFERENCE_DESIGN_TARGET = (PlantedKey::MAX_LENGTH * REFERENCE_DESIGN_SHARE).floor

  LENGTH_LINE = %(- Keep each functional requirement and each constraint to #{SystemDesign.guided_steps.short_text_target} characters or fewer, ) +
                %(and "reference_design" to #{REFERENCE_DESIGN_TARGET} characters or fewer.)

  CONSTRAINT_COUNT_LINE = "- Write exactly #{SystemDesign::CONSTRAINT_COUNT.to_a.to_sentence(two_words_connector: ' or ', last_word_connector: ', or ')} " \
                          "constraints, never more; fold any further limit into one of them or into the scenario."

  def self.guidance(vocabulary:, support_mode:)
    <<~GUIDANCE.chomp
      - The "system_design" section is a DESIGN FROM REQUIREMENTS task, not a coding task. Write a short realistic scenario (2-4 sentences), #{range(SystemDesign::REQUIREMENT_COUNT)} functional requirements (each one thing the system must do) and #{range(SystemDesign::CONSTRAINT_COUNT)} constraints that shape the design (each with a real number or a real limit). The question states one open design objective in one sentence.
      - The requirements and constraints must be enough to design from: someone who reads only them never has to guess at an unstated requirement.
      - Ask only for the reasoning the level calls for. A junior task never asks about scale, replication or sharding.
      #{MODE_GUIDANCE.fetch(support_mode || ExerciseSection::SupportModes::INDEPENDENT)}
      - "answer_key" is HIDDEN grading data. "reference_design" is one viable design in 4-8 sentences: the parts, what each one owns, how they interact, and how it meets each constraint. "key_decisions" lists #{range(SystemDesign::KEY_DECISION_COUNT)} decisions it turns on, each tied to the requirement or constraint that drives it. Never restate or hint at either in "title", "scenario", "question", "teaching_note" or any step.
      #{CONSTRAINT_COUNT_LINE}
      #{LENGTH_LINE}
      - Choose the system_design concept from this vocabulary, exactly one: #{vocabulary.join(", ")}
    GUIDANCE
  end

  def self.range(count) = "#{count.min}-#{count.max}"

  def self.schema_fragment(support_mode:)
    <<~SCHEMA.chomp
      "system_design": {
          "title":    "string — short name for the system",
          "scenario": "string — 2-4 sentences: who uses the system and what it is for",
          "functional_requirements": ["string — one thing the system must do", "string — another"],
          "constraints": ["string — a constraint that shapes the design, with a real number or limit", "string — another"],
          "question": "string — ONE sentence stating the design objective",#{SystemDesign.guided_schema_fields if support_mode == ExerciseSection::SupportModes::GUIDED}
          "teaching_note": "string — 1-2 sentence hint toward HOW to reason, never the design",
          "concept": "string — exactly one concept from the system_design vocabulary",
          "answer_key": {
            "reference_design": "string — one viable design in 4-8 sentences",
            "key_decisions": ["string — a decision the design turns on, and the requirement or constraint behind it"]
          }
        }
    SCHEMA
  end

  private_class_method :range
end
