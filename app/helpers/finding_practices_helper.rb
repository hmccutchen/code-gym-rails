module FindingPracticesHelper
  def scheduled_findings
    @scheduled_findings ||= current_user.finding_practices.scheduled.includes(:source_response).order(:scheduled_at, :id).to_a
  end

  def finding_review_choice(response, section)
    source = FindingSource.for(response, section)
    return unless source

    practice = response.finding_practices.detect { |row| row.section_key == section }
    return if practice && (practice.finding_key != source.finding_key || !practice.current_source)
    return if practice&.status == "resolved"

    render "shared/finding_choice", response: response, source: source, practice: practice
  end

  def finding_decision(label, response, source, practice, intent, replace: nil)
    destination = { "dashboard" => "today", "history" => "history", "progress" => "progress" }.fetch(controller_name)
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
end
