class FindingPracticesController < ApplicationController
  skip_before_action :require_provider

  def create
    result = FindingPracticeAction.new(user: current_user, response_id: params[:response_id], input: decision_params).call
    level = %i[full stale invalid].include?(result) ? :alert : :notice
    redirect_to destination, status: :see_other, flash: { level => t("finding_practices.actions.#{result}") }
  end

  private

  def decision_params
    params.permit(:intent, :section_key, :finding_key, :expected_state, :replace_id, :replace_state).to_h.symbolize_keys
  end

  def destination
    case params[:return_to]
    when "today" then root_path(anchor: "ai-review")
    when "history"
      page = Integer(params[:page].to_s, 10, exception: false)
      history_path(page: (page if page&.positive?), anchor: "response-#{params[:response_id]}")
    else progress_path
    end
  end
end
