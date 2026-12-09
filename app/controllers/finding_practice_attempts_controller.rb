class FindingPracticeAttemptsController < ApplicationController
  include ProviderFailureRendering

  skip_before_action :require_provider, only: :show

  def create
    input = source_params
    outcome = ImmediateFindingPractice.start(user: current_user, response_id: params[:response_id],
      section_key: input[:section_key], finding_key: input[:finding_key])
    redirect_after(outcome)
  end

  def show
    @attempt = current_user.finding_practice_attempts.find(params[:id])
    @practice = @attempt.finding_practice
    @generation_contested = @attempt.artifact.nil? && @practice.graded_source&.contested?(@practice.source_response)
    @retryable = ImmediateFindingPractice.retryable?(@attempt)
  end

  def update
    outcome = ImmediateFindingPractice.submit(user: current_user, attempt_id: params[:id], answer: answer_params[:answer])
    redirect_after(outcome)
  end

  def retry
    redirect_after ImmediateFindingPractice.retry(user: current_user, attempt_id: params[:id])
  end

  private

  def source_params
    params.permit(:section_key, :finding_key)
  end

  def answer_params = params.permit(:answer)

  def redirect_after(outcome)
    if outcome.error
      surface = outcome.status == :grading_failed ? :review : :generation
      flash[:alert] = provider_failure_text(outcome.error, surface).brief
    end
    case outcome.status
    when :ready, :completed, :busy, :generation_failed, :grading_failed
      redirect_to finding_practice_attempt_path(outcome.attempt), status: :see_other
    when :invalid_answer
      redirect_to finding_practice_attempt_path(outcome.attempt), status: :see_other,
        alert: t("finding_attempts.invalid_answer", count: FindingPracticeAttempt::MAX_ANSWER_LENGTH)
    when :stale
      redirect_to history_path, status: :see_other, alert: t("finding_practices.actions.stale")
    else
      raise ArgumentError, "Unknown immediate finding practice outcome: #{outcome.status}"
    end
  end
end
