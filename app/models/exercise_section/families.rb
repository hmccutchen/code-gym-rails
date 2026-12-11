# Design notes: docs/code-notes/app/models/exercise_section/families.md
module ExerciseSection::Families
  CODE_REVIEW          = "code_review".freeze
  SYSTEM_DESIGN        = "system_design".freeze
  ENGINEERING_JUDGMENT = "engineering_judgment".freeze
  IMPLEMENTATION       = "implementation".freeze
  DEBUGGING            = "debugging".freeze

  ALL = [ CODE_REVIEW, SYSTEM_DESIGN, ENGINEERING_JUDGMENT, IMPLEMENTATION, DEBUGGING ].freeze

  def self.group(items)
    unknown = items.map(&:family) - ALL
    raise ArgumentError, "#{unknown.uniq.join(', ')} is not a listed family" if unknown.any?

    by_family = items.group_by(&:family)
    ALL.filter_map { |family| [ family, by_family[family] ] if by_family.key?(family) }
  end

  def self.for_bucket(bucket)
    ALL & ExerciseSection.offered.select { |kind| ConceptBucket.records_into?(kind.key, bucket) }.map(&:family)
  end
end
