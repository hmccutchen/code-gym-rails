# Design notes: docs/code-notes/app/models/daily_plan/support_mode.md
module DailyPlan::SupportMode
  def self.for(plan, kind_rungs:)
    plan.kinds.select { |kind| kind.support_variants.any? }.to_h { |kind| [ kind.key, mode_for(kind, plan, kind_rungs) ] }
  end

  def self.mode_for(kind, plan, kind_rungs)
    return ExerciseSection::SupportModes::INDEPENDENT unless kind.guided_format?(plan: plan)

    choose(kind, requested: plan.requested_support_modes[kind.key], targeted: plan.targets?(kind),
                 standing: plan.standing_support_modes[kind.key], rung: kind_rungs[kind.key],
                 guided_passes: plan.guided_passes.fetch(kind.key, 0))
  end
  private_class_method :mode_for

  def self.choose(kind, requested:, targeted:, standing:, rung:, guided_passes: 0)
    requested || (ExerciseSection::SupportModes::INDEPENDENT if targeted) || standing ||
      kind.default_support_mode(rung, guided_passes: guided_passes)
  end

  def self.standing(settings)
    return {} unless settings.is_a?(Hash)

    ExerciseSection.all.to_h { |kind| [ kind.key, standing_mode(kind, settings) ] }.compact
  end

  def self.standing_mode(kind, settings)
    return stored_mode(kind, settings["section_kind_support_modes"]) if kind.support_choice_apart?

    stored = settings["section_kind_variants"]
    kind.support_variants.find { |variant| stored.is_a?(Hash) && variant.key == stored[kind.key] && kind.standing_variant(variant.key) }&.mode
  end

  def self.stored_mode(kind, stored)
    mode = stored[kind.key] if stored.is_a?(Hash)
    mode if kind.support_mode?(mode)
  end
  private_class_method :standing_mode, :stored_mode
end
