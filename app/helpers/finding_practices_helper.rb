module FindingPracticesHelper
  def scheduled_findings
    @scheduled_findings ||= current_user.finding_practices.scheduled.includes(:source_response).order(:scheduled_at, :id).to_a
  end

  def finding_review_choice(response, section)
    practice = response.finding_practices.detect { |row| row.section_key == section }
    source = practice ? practice.current_source : FindingSource.for(response, section)
    unless source
      attempt = practice&.finding_practice_attempt
      return immediate_finding_link(attempt) if attempt&.status == "completed" || (attempt&.artifact.present? && practice.graded_source)

      return
    end
    return immediate_finding_link(practice.finding_practice_attempt) if practice&.status == "resolved"

    render "shared/finding_choice", response: response, source: source, practice: practice,
      shown_concepts: finding_shown_concepts(response)
  end

  def finding_resource_line(source, shown_concepts: [])
    resource = FindingResource.for(criterion: source.criterion, bucket: source.bucket, language: current_user.language,
      written: written_concepts, shown: shown_concepts)
    return unless resource

    tag.p(class: "finding-resource") { safe_join([ t("finding_practices.resource.lead"), " ", finding_resource_link(resource) ]) }
  end

  def finding_aids_line(evidence)
    aids = evidence.aids
    return unless aids
    return t("finding_practices.aids.not_recorded") unless aids.recorded

    used = { hint: aids.hint?, reference: aids.reference?, duck: aids.duck? }.select { |_, shown| shown }.keys
    t("finding_practices.aids.used", help: used.map { |aid| t("finding_practices.aids.#{aid}") }.to_sentence) if used.any?
  end

  def immediate_finding_action(response, source, practice)
    attempt = practice&.finding_practice_attempt
    if attempt
      immediate_finding_link(attempt)
    elsif ImmediateFindingPlan.eligible?(user: current_user, source: source, language: response.daily_exercise.language, paused_concepts: paused_finding_concepts)
      button_to t("finding_attempts.start"), response_finding_practice_attempt_path(response),
        params: { section_key: source.section_key, finding_key: source.finding_key },
        class: "btn btn-ghost btn-sm", form: { data: { turbo: false } }
    end
  end

  def immediate_finding_link(attempt)
    return unless attempt

    label = attempt.status == "completed" ? "view_result" : "resume"
    link_to t("finding_attempts.#{label}"), finding_practice_attempt_path(attempt), class: "btn btn-ghost btn-sm"
  end

  def finding_decision(label, response, source, practice, intent, replace: nil)
    destination = { "dashboard" => "today", "history" => "history", "progress" => "progress", "finding_practice_attempts" => "progress" }.fetch(controller_name)
    fields = { section_key: source.section_key, finding_key: source.finding_key, intent: intent,
      expected_state: FindingPractice.state_token(practice), return_to: destination }
    fields[:page] = @pagy.page if destination == "history"
    fields.merge!(replace_id: replace.id, replace_state: FindingPractice.state_token(replace)) if replace
    button_to label, response_finding_practice_path(response), method: :post, params: fields,
      class: "btn btn-ghost btn-sm", form: { data: { turbo: false } }
  end

  def finding_source_label(practice)
    t("finding_practices.source", section: t("sections.#{practice.section_key}.name"),
      date: l(practice.source_response.date, format: :long))
  end

  private

  def finding_shown_concepts(response)
    response.section_keys.filter_map { |section| review_short_version(response, section) }
            .map { |short_version| [ short_version.reference.concept, short_version.bucket ] }
  end

  def written_concepts
    @written_concepts ||= current_user.concept_references.pluck(:concept, :language).to_set
  end

  def finding_resource_link(resource)
    case resource.type
    when :lesson
      link_to t("finding_practices.resource.lesson", lesson: resource.lesson.humanize, section: resource.heading),
        learn_lesson_path(lesson: resource.lesson, anchor: LearnLessons.section_anchor(resource.heading))
    when :concept
      link_to resource.concept.humanize, learn_concept_path(bucket: resource.bucket, concept: resource.concept)
    when :recognition
      link_to t("finding_practices.resource.recognition", group: t("learn.groups.#{resource.group_key}").downcase),
        learn_path(anchor: learn_group_anchor(resource.bucket, resource.group))
    end
  end

  def paused_finding_concepts
    @paused_finding_concepts ||= current_user.concept_masteries.tier_paused.pluck(:language, :concept).to_set
  end
end
