class ExerciseSection::DifficultyDefinition < Data.define(:rung, :expectation)
  def standard = KindDifficulty::LEVEL_DEFINITIONS.fetch(rung)

  def to_s = "#{standard} #{expectation}"
end
