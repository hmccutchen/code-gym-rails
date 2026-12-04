class DailyRecallsController < ApplicationController
  skip_before_action :require_provider

  # POST /daily_recall/offer
  def offer
    render_outcome DailyRecallSession.offer(user: current_user, draft_scope: params[:draft_scope])
  end

  # POST /daily_recall
  def create
    render_outcome DailyRecallSession.complete(user: current_user, id: params[:id], date: params[:date],
      status: params[:status], choice_id: params[:choice_id])
  end

  private

  def render_outcome(outcome)
    case outcome.status
    when :offered, :omitted, :completed then render json: outcome.payload
    when :stale then render_json_error(t("daily_recall.stale"), status: :conflict, outcome: "stale")
    when :not_found then render_json_error(t("daily_recall.unavailable"), status: :not_found)
    when :invalid then render_json_error(t("daily_recall.invalid"), status: :unprocessable_content)
    else raise ArgumentError, "Unhandled recall outcome: #{outcome.status.inspect}"
    end
  end
end
