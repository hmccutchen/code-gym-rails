# Design notes: docs/code-notes/app/models/exercise_section/system_design/generation.md
module ExerciseSection::SystemDesign::Generation
  SystemDesign = ExerciseSection::SystemDesign
  Parts = SystemDesign::Parts

  MODE_GUIDANCE = {
    ExerciseSection::SupportModes::INDEPENDENT => <<~TEXT.chomp,
      - This system_design section is INDEPENDENT: the learner decides how to break the design down. Nothing they can see may name the parts to build, a data store, a queue, a pattern or an architecture. Leave out "parts" and "synthesis".
    TEXT
    ExerciseSection::SupportModes::GUIDED => <<~TEXT.chomp
      - This system_design section is GUIDED: "parts" breaks the design into #{Parts::PART_COUNT.min}-#{Parts::PART_COUNT.max} steps chosen to fit this exercise, such as responsibilities, boundaries, data ownership, interactions, failure handling or a trade-off. Each step is either a choice or a short written answer.
      - A choice step has "prompt", "best_option" (the option that fits the stated requirements best), "other_options" (#{Parts::OTHER_OPTION_COUNT.min}-#{Parts::OTHER_OPTION_COUNT.max} options a reasonable engineer might pick that fit worse, never obviously wrong) and "why" (hidden grading data: why the best option fits). A written step has "prompt" alone.
      - "synthesis" asks the learner to describe the whole design in their own words. The steps must not add up to the full design, so the synthesis still takes thought.
    TEXT
  }.freeze

  def self.guidance(vocabulary:, support_mode:)
    <<~GUIDANCE.chomp
      - The "system_design" section is a DESIGN FROM REQUIREMENTS task, not a coding task. Write a short realistic scenario (2-4 sentences), #{range(SystemDesign::REQUIREMENT_COUNT)} functional requirements (each one thing the system must do) and #{range(SystemDesign::CONSTRAINT_COUNT)} constraints that shape the design (each with a real number or a real limit). The question states one open design objective in one sentence.
      - The requirements and constraints must be enough to design from: someone who reads only them never has to guess at an unstated requirement.
      - Ask only for the reasoning the level calls for. A junior task never asks about scale, replication or sharding.
      #{MODE_GUIDANCE.fetch(support_mode || ExerciseSection::SupportModes::INDEPENDENT)}
      - "answer_key" is HIDDEN grading data. "reference_design" is one viable design in 4-8 sentences: the parts, what each one owns, how they interact, and how it meets each constraint. "key_decisions" lists #{range(SystemDesign::KEY_DECISION_COUNT)} decisions it turns on, each tied to the requirement or constraint that drives it. Never restate or hint at either in "title", "scenario", "question", "teaching_note" or any step.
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
          "question": "string — ONE sentence stating the design objective",#{guided_fields if support_mode == ExerciseSection::SupportModes::GUIDED}
          "teaching_note": "string — 1-2 sentence hint toward HOW to reason, never the design",
          "concept": "string — exactly one concept from the system_design vocabulary",
          "answer_key": {
            "reference_design": "string — one viable design in 4-8 sentences",
            "key_decisions": ["string — a decision the design turns on, and the requirement or constraint behind it"]
          }
        }
    SCHEMA
  end

  def self.guided_fields
    <<~FIELDS.chomp.prepend("\n").gsub("\n", "\n    ")
      "parts": [
        { "prompt": "string — a choice step", "best_option": "string", "other_options": ["string"], "why": "string — hidden" },
        { "prompt": "string — a written step" }
      ],
      "synthesis": "string — asks for the whole design in their own words",
    FIELDS
  end
  private_class_method :range, :guided_fields
end
