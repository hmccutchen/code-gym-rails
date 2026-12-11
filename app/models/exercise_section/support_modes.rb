# Design notes: docs/code-notes/app/models/exercise_section/support_modes.md
module ExerciseSection::SupportModes
  GUIDED      = "guided".freeze
  INDEPENDENT = "independent".freeze
  MODES       = [ GUIDED, INDEPENDENT ].freeze
  GUIDED_RUNGS = %w[junior].freeze
  GUIDED_PASSES_TO_INDEPENDENT = 3

  Variant = Data.define(:kind_key, :mode) do
    def key = "#{kind_key}_#{mode}"

    def family = ExerciseSection.find(kind_key).family

    def eligible_context?(**) = true

    def plan_fields(**) = { requested_support_modes: { kind_key => mode } }

    def delivered?(section, **) = section.is_a?(Hash) && section["support_mode"] == mode
  end

  def self.guided?(section) = section.is_a?(Hash) && section["support_mode"] == GUIDED

  def support_variants = MODES.map { |mode| Variant.new(kind_key: key, mode: mode) }

  def default_support_mode(rung, guided_passes: 0)
    GUIDED_RUNGS.include?(rung) && guided_passes < GUIDED_PASSES_TO_INDEPENDENT ? GUIDED : INDEPENDENT
  end

  def mastery_evidence?(section) = !ExerciseSection::SupportModes.guided?(section)
end
