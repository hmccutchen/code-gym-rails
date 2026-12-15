# Design notes: docs/code-notes/app/models/daily_plan/code_review_format.md
class DailyPlan::CodeReviewFormat
  KIND = ExerciseSection::CodeReview
  UNSET = { pr_review_target: nil, variant_resolved: false, requested_support_modes: {} }.freeze

  def initialize(context, language, choose:, roll_mode:, automatic:)
    @roll_mode, @automatic = roll_mode, automatic
    owner, variant = requested(context)
    format = variant if owner == KIND && KIND.format_variant?(variant)
    @other_owner, @other_fields = owner, choose.call(variant) if variant && !format
    chosen = format || standing(context, language)
    @chosen = UNSET.merge(choose.call(chosen), variant_resolved: true) if chosen
    @standing = @chosen && !format
  end

  def requested? = @chosen.present? && !@standing

  def gives_way?(finding_kind) = @standing && finding_kind == KIND.key

  def mode(finding_kind: nil)
    return KIND.finding_host_fields.fetch(:code_review_mode) if gives_way?(finding_kind)

    @chosen ? @chosen.fetch(:code_review_mode) : rolled_mode
  end

  def for(kinds, finding_kind: nil)
    fields = code_review_fields(kinds, finding_kind)
    @other_fields && kinds.include?(@other_owner) ? fields.merge(@other_fields) : fields
  end

  private

  def code_review_fields(kinds, finding_kind)
    return UNSET.merge(KIND.finding_host_fields) if gives_way?(finding_kind) && kinds.include?(KIND)
    return @chosen if @chosen && kinds.include?(KIND)

    @automatic_fields ||= UNSET.merge(@automatic.call(rolled_mode))
  end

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
    return unless KIND.format_variant?(variant) &&
                  variant.eligible_context?(language: language, rung: context.fetch(:kind_rungs)[KIND.key],
                                            existing_concepts: context.fetch(:existing_concepts, []))

    variant
  end
end
