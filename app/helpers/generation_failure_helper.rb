module GenerationFailureHelper
  # A provider failure is a whole sentence; any other stored message is a clause following the "Couldn't generate" prefix.
  def regeneration_failure_line(user, exercise)
    overrun = exercise.dated_before_today?
    message = user.generation_failure_message(surface: overrun ? :generation : :regeneration)
    return message if user.last_generation_failure.present?

    t(overrun ? "dashboard.exercise.overrun_generation_failed" : "dashboard.exercise.regeneration_failed", error: message)
  end

  def model_settings_repair_link(user, kind)
    return if user.ai_model_preferences.nil? || kind != "setup"

    link_to t("provider_failures.setup.model_settings_link"), setup_path(anchor: "ai-models")
  end

  def grading_provider_label(user)
    preferences = AiModelPreferences.for(user)
    preferences ? AiProvider.label(preferences.target_for(:grading)&.fetch("provider")) : user.provider_label
  end

  def review_failure(response)
    failure = response.review_errors.values.max_by { |entry| entry["at"].to_s }
    return if failure.nil?

    kind = failure["kind"] || "other"
    failed_at = failure["at"].present? ? Time.zone.parse(failure["at"]) : response.updated_at
    surface = response.reviewed? ? :review_partial : :review
    ProviderFailureText.new(kind, provider: failure["provider"] || response.user.provider, surface: surface, failed_at: failed_at,
                            zone: response.user.effective_time_zone, retry_after: failure["retry_after"])
  end
end
