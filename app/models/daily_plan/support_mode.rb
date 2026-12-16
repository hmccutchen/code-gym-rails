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

  def self.standing(stored)
    return {} unless stored.is_a?(Hash)

    ExerciseSection.all.to_h { |kind| [ kind.key, kind.support_variants.find { |variant| variant.key == stored[kind.key] && kind.standing_variant(variant.key) }&.mode ] }.compact
  end
end
