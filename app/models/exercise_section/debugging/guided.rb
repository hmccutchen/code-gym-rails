# Design notes: docs/code-notes/app/models/exercise_section/debugging/guided.md
module ExerciseSection::Debugging::Guided
  HINT_FIELD = "hint".freeze
  MAX_HINT_LENGTH = 240
  ROLES = %i[first middle last].freeze

  def self.on?(section) = ExerciseSection::SupportModes.guided?(section)

  def self.mode?(support_mode) = support_mode == ExerciseSection::SupportModes::GUIDED

  def self.role(number, total)
    return :first if number <= 1

    number >= total ? :last : :middle
  end

  def self.sub_prompts(role) = I18n.t("sections.debugging.guided.sub_prompts.#{role}")

  def self.labels(section, number)
    on?(section) ? sub_prompts(role(number, ExerciseSection::Debugging::Stages.count(section))) : []
  end

  def self.all_labels(section) = on?(section) ? ROLES.flat_map { |role| sub_prompts(role) } : []

  def self.usable_hint?(value) = value.is_a?(String) && value.strip.present? && value.strip.length <= MAX_HINT_LENGTH

  def self.hints_usable?(section, stages)
    usable_hint?(section[HINT_FIELD]) && stages.all? { |stage| usable_hint?(stage[HINT_FIELD]) }
  end

  def self.stage_hint(stage, support_mode) = mode?(support_mode) ? { HINT_FIELD => stage[HINT_FIELD].strip } : {}

  def self.arrange_stage_one_hint!(section, support_mode)
    return section.delete(HINT_FIELD) unless mode?(support_mode)

    section[HINT_FIELD] = section[HINT_FIELD].strip
  end
end
