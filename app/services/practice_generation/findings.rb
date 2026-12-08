class PracticeGeneration::Findings
  def self.capture(user, date:)
    sources = []
    acceptances = {}
    maintenance = []
    normal_retry = []
    practices = user.finding_practices.scheduled.where(daily_responses: { date: ...date })
      .preload(source_response: %i[daily_exercise review_follow_up_sections]).order(:scheduled_at, :id).to_a
    paused = user.concept_masteries.tier_paused.pluck(:language, :concept).to_set unless practices.empty?
    practices.each do |practice|
      source = practice.current_source
      next unless source && !paused.include?([ source.bucket, source.concept ])

      sources << source
      acceptances[source.finding_key] = practice.acceptance_identity
      maintenance << source.finding_key if maintenance_spent?(user, practice, date)
      normal_retry << source.finding_key if FindingReviewEvidence.normal_retry_required?(practice)
    end
    { scheduled_findings: sources, finding_acceptances: acceptances, served_finding_maintenance: maintenance, normal_retry_findings: normal_retry }
  end

  def self.notes(user, context, judged, language:)
    target = judged.finding_target
    return unless target.nil? || target.is_a?(Hash)
    notes = judged.plan_notes.except("finding_target", "finding_acceptance", "finding_maintenance")
    key = target ? target["finding_key"] : judged.plan_notes["finding_maintenance"]
    return notes unless target || key

    source = context.fetch(:scheduled_findings, []).find { |entry| entry.finding_key == key }
    if target
      return unless source && deliverable?(user, source, target, judged, language)
    else
      return notes unless source && maintenance_delivered?(judged, language)
    end
    captured = context.fetch(:finding_acceptances).fetch(key)
    practice = user.finding_practices.scheduled.find_by(id: captured.fetch("practice_id"))
    return notes unless practice && practice.acceptance_identity == captured && practice.current_source == source && !paused?(user, source)

    target ? notes.merge("finding_target" => target, "finding_acceptance" => captured) : notes.merge("finding_maintenance" => captured.merge("finding_key" => key))
  end

  def self.deliverable?(user, source, target, judged, language)
    key = source.section_key
    section = judged.problem_set[key]
    criterion = FindingCriterion.find(source.criterion, version: source.criterion_version)
    assignment = judged.plan_notes.dig("practice_schedule", "assignments", key)
    return false unless judged.problem_set.keys == [ key ] && section.is_a?(Hash) && section["concept"] == source.concept
    return false unless assignment && assignment.values_at("bucket", "concept") == [ source.bucket, source.concept ]
    return false if maintenance?(assignment)
    return false unless user.language_for_today == language && source.bucket == ConceptBucket.for(key, language)
    return false unless source.user_id == user.id && FindingCriterion.anchored?(section, criterion, target["artifact_quote"])

    target.eql?(FindingJudgment.target_for(source, section, target.fetch("artifact_quote")))
  end
  private_class_method :deliverable?

  def self.maintenance_delivered?(judged, language)
    note = judged.plan_notes["practice_schedule"]
    return false unless note && note["selected_kinds"] == judged.problem_set.keys && judged.problem_set.one?

    kind, section = judged.problem_set.first
    assignment = note.dig("assignments", kind)
    assignment && maintenance?(assignment) && section.is_a?(Hash) && section["concept"] == assignment["concept"] &&
      assignment["bucket"] == ConceptBucket.for(kind, language) &&
      ConceptBucket.valid_kind_identity?(kind: kind, concept: section["concept"], bucket: assignment["bucket"])
  end
  private_class_method :maintenance_delivered?

  def self.maintenance?(assignment) = %w[retention drill].include?(assignment["reason"])
  private_class_method :maintenance?

  def self.maintenance_spent?(user, practice, date)
    key = practice.finding_key
    delivered = { "finding_acceptance" => practice.acceptance_identity, "finding_target" => { "finding_key" => key } }
    maintenance = { "finding_maintenance" => practice.acceptance_identity.merge("finding_key" => key) }
    user.daily_exercises.where(date: ...date).where("plan_notes @> ? OR plan_notes @> ?", maintenance.to_json, delivered.to_json)
      .order(date: :desc, id: :desc).pick(Arel.sql("plan_notes ? 'finding_maintenance'"))
  end
  private_class_method :maintenance_spent?

  def self.paused?(user, source) = user.concept_masteries.tier_paused.exists?(concept: source.concept, language: source.bucket)
  private_class_method :paused?
end
