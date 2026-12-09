class TrainingFocusesController < ApplicationController
  skip_before_action :require_provider

  def update
    input = focus_params
    outcome = TrainingFocus.update(user_id: current_user.id, topic: input[:topic], baseline: input[:baseline])
    return redirect_to(login_path, alert: t("flash.application.login_required"), status: :see_other) if outcome == :deleted

    feedback = %i[saved unchanged].include?(outcome) ? :notice : :alert
    flash[:training_focus_error] = true if feedback == :alert
    redirect_to setup_path(anchor: "training-focus"), status: :see_other, feedback => t("flash.training_focus.#{outcome}")
  end

  private

  def focus_params
    form = params[:training_focus]
    form.is_a?(ActionController::Parameters) ? form.permit(:topic, :baseline) : {}
  end
end
