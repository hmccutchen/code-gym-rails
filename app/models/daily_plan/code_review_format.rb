# Design notes: docs/code-notes/app/models/daily_plan/code_review_format.md
class DailyPlan::CodeReviewFormat
  KIND = ExerciseSection::CodeReview
  UNSET = { pr_review_target: nil, variant_resolved: false }.freeze

  def initialize(context, language, choose:, roll_mode:, automatic:)
    @roll_mode, @automatic = roll_mode, automatic
    @owner, variant = requested(context) || standing(context, language)
    @chosen = UNSET.merge(choose.call(variant), variant_resolved: true) if variant
    @standing = @chosen && !context&.dig(:requested_variant)
  end

  def requested? = @chosen.present? && !@standing

  def mode(finding_kind: nil)
    return KIND.finding_host_fields.fetch(:code_review_mode) if planted_finding?(finding_kind)

    @chosen ? @chosen.fetch(:code_review_mode) : rolled_mode
  end

  def for(kinds, finding_kind: nil)
    return UNSET.merge(KIND.finding_host_fields) if planted_finding?(finding_kind) && kinds.include?(KIND)
    return @chosen if @chosen && kinds.include?(@owner)

    @automatic_fields ||= UNSET.merge(@automatic.call(rolled_mode))
  end

  private

  def planted_finding?(finding_kind) = @standing && finding_kind == KIND.key

  def rolled_mode = @rolled_mode ||= @roll_mode.call

  def requested(context)
    key = context&.dig(:requested_variant)
    return unless key

    kind = ExerciseSection.find(context.fetch(:requested_kind))
    variant = kind&.addition_variant(key)
    raise ArgumentError, "Unknown requested variant for this kind" unless variant

    [ kind, variant ]
  end

  def standing(context, language)
    stored = context&.dig(:settings, "section_kind_variants")
    variant = KIND.standing_variant(stored[KIND.key]) if stored.is_a?(Hash)
    return unless variant&.eligible_context?(language: language, rung: context.fetch(:kind_rungs)[KIND.key],
                                             existing_concepts: context.fetch(:existing_concepts, []))

    [ KIND, variant ]
  end
end
