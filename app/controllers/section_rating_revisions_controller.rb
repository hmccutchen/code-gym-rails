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
    anchor = "rating-#{params[:response_id]}-#{section}"
    return root_path(anchor: anchor) unless params[:return_to] == "history"

    page = Integer(params[:page].to_s, 10, exception: false)
    history_path(page: (page if page && page > 1), anchor: anchor)
  end
end
