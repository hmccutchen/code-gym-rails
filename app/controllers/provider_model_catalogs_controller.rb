class ProviderModelCatalogsController < ApplicationController
  skip_before_action :require_provider
  before_action :no_store

  REFRESH_STATUSES = {
    queued: :accepted,
    busy: :accepted,
    current: :ok,
    cooldown: :too_many_requests,
    missing_connection: :not_found,
    temporary_failure: :service_unavailable
  }.freeze

  # GET /setup/model_catalogs
  def index
    catalogs = ProviderCatalogRefresh.providers_for(current_user).map do |provider|
      catalog = ProviderModelCatalog.for_connection(current_user, provider)
      { provider: provider, entries: visible_entries(catalog), last_success_at: catalog&.last_success_at,
        last_attempt_at: catalog&.last_attempt_at, refresh_status: catalog&.refresh_status }
    end
    render json: { catalogs: catalogs }
  end

  # POST /setup/model_catalogs/:provider/refresh
  def refresh
    provider = params[:provider]
    if ProviderCatalogRefresh.providers_for(current_user).include?(provider)
      outcome = RefreshProviderModelCatalogJob.request(user_id: current_user.id, provider: provider, manual: true)
    else
      outcome = :missing_connection
    end
    status = REFRESH_STATUSES.fetch(outcome)
    return redirect_after_refresh(outcome) if request.format.html?
    return head :not_found if outcome == :missing_connection

    render json: { status: outcome }, status: status
  end

  private

  def redirect_after_refresh(outcome)
    flash_kind = %i[queued busy current].include?(outcome) ? :notice : :alert
    redirect_to setup_path(anchor: "ai-models"), status: :see_other,
      flash_kind => t("flash.provider_model_catalogs.#{outcome}")
  end

  def visible_entries(catalog)
    Array(catalog&.entries).map do |entry|
      status = ModelCompatibility.effective_status(entry)
      source = entry.slice("id", "name", "deprecated", "deprecated_at", "shutdown_at", "pricing", "source_updated_at", "reason")
      source["reason"] = "retired" if status == "retired"
      source.merge("status" => status, "responsibilities" => ModelCompatibility.available_responsibilities(entry))
    end
  end
end
