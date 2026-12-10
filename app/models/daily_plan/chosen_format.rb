# Design notes: docs/code-notes/app/models/daily_plan.md
module DailyPlan::ChosenFormat
  def self.requested(context, choose)
    key = context&.dig(:requested_variant)
    return unless key

    variant = ExerciseSection.find(context.fetch(:requested_kind))&.addition_variant(key)
    raise ArgumentError, "Unknown requested variant for this kind" unless variant

    choose.call(variant)
  end

  def self.standing(context, language, choose)
    stored = context&.dig(:settings, "section_kind_variants")
    return unless stored.is_a?(Hash)

    variant = ExerciseSection.all.lazy.filter_map { |kind| fitting(kind, stored[kind.key], context, language) }.first
    choose.call(variant) if variant
  end

  def self.fitting(kind, key, context, language)
    variant = kind.standing_variant(key)
    return unless variant && !DailyPlan::FindingOpportunity.waits_on?(context, kind)

    variant if variant.eligible_context?(language: language, rung: context.fetch(:kind_rungs)[kind.key],
                                         existing_concepts: context.fetch(:existing_concepts, []))
  end
  private_class_method :fitting
end
