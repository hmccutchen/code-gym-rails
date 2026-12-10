# Design notes: docs/code-notes/app/models/daily_plan/support_mode.md
module DailyPlan::SupportMode
  def self.for(plan, kind_rungs:)
    plan.kinds.select { |kind| kind.support_variants.any? }.to_h do |kind|
      [ kind.key, choose(kind, requested: plan.requested_support_modes[kind.key], targeted: targeted?(plan, kind),
                               standing: plan.standing_support_modes[kind.key], rung: kind_rungs[kind.key]) ]
    end
  end

  def self.choose(kind, requested:, targeted:, standing:, rung:)
    requested || (ExerciseSection::SupportModes::INDEPENDENT if targeted) || standing || kind.default_support_mode(rung)
  end

  def self.targeted?(plan, kind)
    return true if plan.assignments.key?(kind.key) || plan.finding_source&.section_key == kind.key

    (kind.fourth? ? [ plan.fourth_reinforcement, plan.fourth_due_checks ] : [ plan.reinforcement, plan.due_checks ]).any?(&:present?)
  end

  def self.standing(stored)
    return {} unless stored.is_a?(Hash)

    ExerciseSection.all.to_h { |kind| [ kind.key, kind.support_variants.find { |variant| variant.key == stored[kind.key] }&.mode ] }.compact
  end
end
