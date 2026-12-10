# Design notes: docs/code-notes/app/models/section_demand.md
module SectionDemand
  def self.normal?(section)
    section.is_a?(Hash) && KindDifficulty::LEVELS.include?(section["pitched_at"]) && !reduced?(section)
  end

  def self.reduced?(section)
    section.is_a?(Hash) && (section["eased"] == true || ExerciseSection::SupportModes.guided?(section))
  end
end
