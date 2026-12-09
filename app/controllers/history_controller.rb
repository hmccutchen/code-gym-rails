class HistoryController < ApplicationController
  include Pagy::Method

  skip_before_action :require_provider, if: -> { current_user && !current_user.ai_model_preferences.nil? }

  # Pagy's default empty page would show "no sessions yet" to someone who has some; land on the last real page instead.
  rescue_from Pagy::RangeError, with: :redirect_to_last_page

  # GET /history — submitted sessions only; drafts stay on the dashboard.
  def index
    return redirect_to_review if params[:review].present?

    @pagy, @responses = pagy(
      :offset,
      current_user.daily_responses.submitted
                  .includes(:user, :daily_exercise, :review_follow_ups, :review_follow_up_sections, :latest_section_rating_revisions,
                            finding_practices: :finding_practice_attempt)
                  .order(date: :desc),
      limit: DailyResponse::HISTORY_PAGE_SIZE,
      raise_range_error: true
    )
    @review_practices = FindingReviewEvidence.practices_for(current_user, @responses)
  end

  private

  def redirect_to_review
    submitted = current_user.daily_responses.submitted
    response = submitted.find(params[:review])
    page = submitted.where(date: (response.date + 1.day)..).count.div(DailyResponse::HISTORY_PAGE_SIZE) + 1
    redirect_to history_path(page: (page if page > 1), anchor: "review-#{response.id}")
  end

  def redirect_to_last_page(error)
    redirect_to history_page_path(error.pagy.last)
  end
end
