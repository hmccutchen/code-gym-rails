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
    return head :not_found unless ProviderCatalogRefresh.providers_for(current_user).include?(provider)

    outcome = RefreshProviderModelCatalogJob.request(user_id: current_user.id, provider: provider, manual: true)
    render json: { status: outcome }, status: REFRESH_STATUSES.fetch(outcome)
  end

  private

  def visible_entries(catalog)
    Array(catalog&.entries).map do |entry|
      status = ModelCompatibility.effective_status(entry)
      source = entry.slice("id", "name", "deprecated", "deprecated_at", "shutdown_at", "pricing", "source_updated_at", "reason")
      source["reason"] = "retired" if status == "retired"
      source.merge("status" => status, "responsibilities" => (status == "compatible" ? entry.fetch("routes").keys : []))
    end
  end
end
