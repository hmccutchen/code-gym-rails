# Design notes: docs/code-notes/app/models/exercise_section/support_modes.md
module ExerciseSection::SupportModes
  GUIDED = "guided".freeze
  MODES  = [ GUIDED, "independent" ].freeze

  Variant = Data.define(:kind_key, :mode) do
    def key = "#{kind_key}_#{mode}"

    def eligible_context?(**) = true

    def plan_fields(**) = { support_modes: { kind_key => mode } }

    def delivered?(section, **) = section.is_a?(Hash) && section["support_mode"] == mode
  end

  def self.guided?(section) = section.is_a?(Hash) && section["support_mode"] == GUIDED

  def support_variants = MODES.map { |mode| Variant.new(kind_key: key, mode: mode) }

  def mastery_evidence?(section) = !ExerciseSection::SupportModes.guided?(section)
end
