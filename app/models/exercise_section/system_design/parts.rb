# Design notes: docs/code-notes/app/models/exercise_section/system_design/parts.md
module ExerciseSection::SystemDesign::Parts
  GuidedSteps = ExerciseSection::GuidedSteps

  FIELD = GuidedSteps::FIELD
  SYNTHESIS_FIELD = GuidedSteps::SYNTHESIS_FIELD
  SYNTHESIS_ID = GuidedSteps::SYNTHESIS_ID
  KEY_FIELD = GuidedSteps::KEY_FIELD
  PART_COUNT = (3..5).freeze
  OTHER_OPTION_COUNT = (1..2).freeze

  CONFIG = GuidedSteps::Config.new(
    noun: "design", part_count: PART_COUNT, other_option_count: OTHER_OPTION_COUNT,
    short_text_length: ExerciseSection::SystemDesign::MAX_SHORT_TEXT_LENGTH, key_text_length: PlantedKey::MAX_LENGTH, choices: true,
    step_examples: "responsibilities, boundaries, data ownership, interactions, failure handling or a trade-off",
    fit_basis: "the stated requirements", miss_basis: "a stated requirement or constraint"
  )

  OPTION_IDS = CONFIG.option_ids.freeze
  MAX_WRITTEN_LENGTH = CONFIG.max_written_length

  Step = GuidedSteps::Step

  def self.read(section, answer = nil) = GuidedSteps.read(section, answer)
end
