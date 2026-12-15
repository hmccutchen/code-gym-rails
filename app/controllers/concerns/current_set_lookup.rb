module CurrentSetLookup
  extend ActiveSupport::Concern

  private

  def current_set = current_user.current_exercise!

  def render_set_not_current
    render_json_error(t("errors.set_not_current"), status: :not_found, **not_current_banner)
  end

  def not_current_banner
    { outcome: "not_current", banner: t(current_user.out_of_date_notice(posted_draft_scope)) }
  end

  def stale_set_banner(exercise)
    outcome = exercise.freshness_against(posted_draft_scope) == :replaced ? :replaced : :stale
    { banner: t(StaleSetNotice.newer_set(outcome)) }
  end

  def shown_set_at(scope) = current_user.shown_exercise_at(scope)

  def posted_draft_scope
    nested = params[:response]
    params[:draft_scope].presence || (nested[:draft_scope] if nested.is_a?(ActionController::Parameters))
  end
end
