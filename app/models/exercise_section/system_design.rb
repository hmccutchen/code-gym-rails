# Design notes: docs/code-notes/app/models/exercise_section/system_design.md
class ExerciseSection::SystemDesign < ExerciseSection
  extend ExerciseSection::Dormant
  extend ExerciseSection::SupportModes
  extend StructuredAnswer::Kind

  def self.vocabulary_key
    :system_design
  end
end
