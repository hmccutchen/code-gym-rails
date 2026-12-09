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

    render "shared/finding_choice", response: response, source: source, practice: practice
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

  def paused_finding_concepts
    @paused_finding_concepts ||= current_user.concept_masteries.tier_paused.pluck(:language, :concept).to_set
  end
end
