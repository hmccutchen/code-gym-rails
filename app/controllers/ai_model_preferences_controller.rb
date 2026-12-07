class AiModelPreferencesController < ApplicationController
  skip_before_action :require_provider

  NOTICE_TYPES = { saved: :notice, unchanged: :notice, invalid: :alert, stale: :alert, unavailable: :alert }.freeze

  # PATCH /setup/model_preferences
  def update
    attributes = submitted_attributes
    outcome = attributes ? AiModelPreferenceUpdate.call(user_id: current_user.id, **attributes.symbolize_keys) : :invalid
    return redirect_to(login_path, alert: t("flash.application.login_required"), status: :see_other) if outcome == :deleted

    redirect_to setup_path, status: :see_other, **{ NOTICE_TYPES.fetch(outcome) => t("flash.ai_model_preferences.#{outcome}") }
  end

  private

  def submitted_attributes
    submitted = params[:model_preferences]
    return unless submitted.is_a?(ActionController::Parameters)

    allowed = submitted.permit(:baseline, :default, :reset, overrides: AiModelPreferences::RESPONSIBILITIES)
    return unless submitted.keys.sort == allowed.keys.sort
    return unless valid_overrides?(submitted[:overrides], allowed[:overrides])

    allowed.to_h
  end

  def valid_overrides?(submitted, allowed)
    submitted.nil? || (submitted.is_a?(ActionController::Parameters) && allowed.is_a?(ActionController::Parameters) &&
      submitted.keys.sort == allowed.keys.sort)
  end
end
