# Design notes: docs/code-notes/app/models/daily_plan/finding_opportunity.md
class DailyPlan::FindingOpportunity
  Choice = Data.define(:source, :maintenance_spent, :normal_retry) do
    def practice_entry(entries)
      identity = { kind: source.section_key, concept: source.concept, bucket: source.bucket }
      return identity.merge(reason: "normal_retry", mode: "normal_retry") if normal_retry

      existing = entries.find do |entry|
        (!entry[:kind] || entry[:kind] == source.section_key) &&
          entry.values_at(:concept, :bucket) == [ source.concept, source.bucket ]
      end
      (existing&.slice(:reason, :mode) || { reason: "reinforcement", mode: "normal" }).merge(identity)
    end
  end

  def self.due?(context)
    context.fetch(:active) && !context[:requested_kind] && !context[:replacing_id] && context[:scheduled_findings].present?
  end

  def initialize(plan, context, hosts_for, pool, format)
    @plan, @context, @hosts_for, @pool, @format = plan, context, hosts_for, pool, format
    @rungs = context.fetch(:kind_rungs)
    @variants = {}
  end

  def select(&)
    source = @context.fetch(:scheduled_findings).find { |candidate| eligible?(candidate) }
    return resolved_variant(@plan) unless source

    spent = @context.fetch(:served_finding_maintenance, []).include?(source.finding_key)
    if !spent && owed_maintenance?
      return resolved_variant(@plan).with(finding_maintenance: source.finding_key)
    end

    normal_retry = @context.fetch(:normal_retry_findings, []).include?(source.finding_key)
    choice = Choice.new(source, spent, normal_retry)
    kept = resolved_variant(yield choice, nil)
    return kept.with(finding_maintenance: source.finding_key) if maintenance?(kept)

    planted(kept, choice, &).with(finding_source: source)
  end

  private

  def planted(kept, choice)
    finding_kind = choice.source.section_key
    return kept unless @format.gives_way?(finding_kind)

    resolved_variant(yield choice.with(maintenance_spent: true), finding_kind)
  end

  def eligible?(source)
    kind = ExerciseSection.for(source.section_key)
    hosts = @hosts_for.call(kind.key)
    return false unless @pool.include?(kind) && hosts.can_tag?(kind, source.concept, source.bucket)

    variant = checked_variant(kind, hosts.language)
    files = ExerciseSection::CodeReview.file_range(files: variant.code_review_files, rung: @rungs.fetch(ExerciseSection::CodeReview.key),
                                                   mode: variant.code_review_mode)
    kind.finding_host?(variant, files: files)
  end

  def checked_variant(kind, language)
    fields = @format.for([ kind ], finding_kind: kind.key)
    @variants[kind] ||= [ fields, @plan.with(selected_kinds: [ kind ], **fields).select_delivery_variant(language: language, kind_rungs: @rungs) ]
    @variants[kind].last
  end

  def resolved_variant(plan)
    fields, variant = @variants[plan.kinds.sole]
    return plan unless variant && !plan.variant_resolved && plan.to_h.slice(*fields.keys) == fields

    plan.with(code_review_mode: variant.code_review_mode, code_review_files: variant.code_review_files,
      pr_review_target: variant.pr_review_target, variant_resolved: true)
  end

  def owed_maintenance?
    note = @context.fetch(:note)
    language = @hosts_for.call(@plan.kinds.sole.key).language
    maintenance?(@plan) && note.dig("continuation", "service", language, @plan.kinds.sole.key, "last_lane") == "practice"
  end

  def maintenance?(plan) = %w[retention drill].include?(plan.assignments.dig(plan.kinds.sole.key, :reason))
end
