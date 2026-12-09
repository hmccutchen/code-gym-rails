class ReviewObjectionsController < ApplicationController
  skip_before_action :require_provider

  def create
    input = objection_params
    @section = input[:section]
    @origin = input[:return_to] == "history" ? "history" : "today"
    result = ReviewObjection.record(user: current_user, response_id: params[:response_id],
      section: @section, claim_token: input[:claim_token], body: input[:body])
    return head :not_found if result == :not_found

    @reviewed = current_user.daily_responses.submitted.find_by(id: params[:response_id])
    return head :not_found unless @reviewed

    if %i[saved unchanged].include?(result)
      return redirect_to review_destination, status: :see_other, notice: t("review_objections.#{result}")
    end

    @claims = ReviewObjection.claims_for(@reviewed, @section)
    @body = input[:body]
    @selected = input[:claim_token] if result == :invalid
    @review_path = review_destination(show_section: @claims.any?)
    @error = t("review_objections.#{result}")
    render :retry, status: (result == :stale ? :conflict : :unprocessable_content)
  end

  private

  def objection_params = params.permit(:section, :claim_token, :body, :return_to)

  def review_destination(show_section: true)
    anchor = "objections-#{@reviewed.id}-#{@section}" if show_section
    return root_path(anchor: anchor) if @origin == "today" && @reviewed.date == Date.current

    history_page_path(@reviewed.history_page, anchor: anchor || "response-#{@reviewed.id}")
  end
end
