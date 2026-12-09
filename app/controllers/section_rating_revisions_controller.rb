class SectionRatingRevisionsController < ApplicationController
  skip_before_action :require_provider

  def create
    input = revision_params
    result = SectionRatingRevision.revise(user: current_user, response_id: params[:response_id],
      section: input[:section], rating: input[:rating], expected_revision_id: input[:expected_revision_id])
    return head :not_found if result == :not_found

    level = %i[saved unchanged].include?(result) ? :notice : :alert
    redirect_to destination(input[:section]), status: :see_other, flash: { level => t("section_rating_revisions.actions.#{result}") }
  end

  private

  def revision_params = params.permit(:section, :rating, :expected_revision_id)

  def destination(section)
    reviewed = current_user.daily_responses.submitted.find_by(id: params[:response_id])
    return root_path unless reviewed

    anchor = "rating-#{reviewed.id}-#{section}" if reviewed.rating_revisable?(section)
    return root_path(anchor: anchor) if params[:return_to] != "history" && reviewed.date == Date.current

    history_page_path(reviewed.history_page, anchor: anchor || "response-#{reviewed.id}")
  end
end
