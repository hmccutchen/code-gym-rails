# Design notes: docs/code-notes/app/models/exercise_section/debugging.md
class ExerciseSection::Debugging < ExerciseSection
  extend ExerciseSection::Dormant
  extend ExerciseSection::SupportModes
  extend StructuredAnswer::Kind

  def self.vocabulary_key
    :debugging
  end
end
