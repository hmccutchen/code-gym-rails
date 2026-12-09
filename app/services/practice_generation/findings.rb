class PracticeGeneration::Findings
  def self.capture(user, date:)
    practices = user.finding_practices.scheduled.where(daily_responses: { date: ...date })
      .preload(source_response: %i[daily_exercise review_follow_up_sections review_objections]).order(:scheduled_at, :id).to_a
    paused = user.concept_masteries.tier_paused.pluck(:language, :concept).to_set unless practices.empty?
    eligible = practices.filter_map do |practice|
      source = practice.current_source
      [ practice, source ] if source && !paused.include?([ source.bucket, source.concept ])
    end.to_h
    { scheduled_findings: eligible.values, finding_acceptances: eligible.to_h { |practice, source| [ source.finding_key, practice.acceptance_identity ] },
      served_finding_maintenance: maintenance_keys(user, eligible.keys, date), normal_retry_findings: FindingReviewEvidence.normal_retry_keys(user, eligible.keys) }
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
    practice = user.finding_practices.find_by(id: captured.fetch("practice_id"))
    return notes unless practice
    return (target ? nil : notes) if source.contested?(practice.source_response)
    return notes unless practice.status == "scheduled" && practice.acceptance_identity == captured && practice.graded_source == source && !paused?(user, source)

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

  def self.maintenance_keys(user, practices, date)
    return [] if practices.empty?

    markers = practices.map do |practice|
      key = practice.finding_key
      acceptance = practice.acceptance_identity
      { key: key, maintenance: { finding_maintenance: acceptance.merge("finding_key" => key) },
        delivery: { finding_acceptance: acceptance, finding_target: { finding_key: key } } }
    end
    join = DailyExercise.sanitize_sql_array([ <<~SQL.squish, markers.to_json ])
      JOIN jsonb_to_recordset(?::jsonb) AS finding(key text, maintenance jsonb, delivery jsonb)
        ON plan_notes @> finding.maintenance OR plan_notes @> finding.delivery
    SQL
    latest = user.daily_exercises.where(date: ...date).joins(join).order(Arel.sql("finding.key, date DESC, id DESC"))
      .pluck(Arel.sql("DISTINCT ON (finding.key) finding.key"), Arel.sql("plan_notes ? 'finding_maintenance'")).to_h
    practices.filter_map { |practice| practice.finding_key if latest[practice.finding_key] }
  end
  private_class_method :maintenance_keys

  def self.paused?(user, source) = user.concept_masteries.tier_paused.exists?(concept: source.concept, language: source.bucket)
  private_class_method :paused?
end
