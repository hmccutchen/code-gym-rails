class RefreshProviderModelCatalogJob < ApplicationJob
  queue_as :provider_calls
  queue_with_priority JobPriority::BACKGROUND

  def self.request(user_id:, provider:, manual: false)
    ProviderCatalogRefresh.request(user_id: user_id, provider: provider, manual: manual) do |**arguments|
      perform_later(**arguments)
    end
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed, ActiveRecord::QueryCanceled => error
    Rails.logger.warn("[provider_catalog_request_failed] user=#{user_id} error=#{error.class}")
    :temporary_failure
  end

  def perform(user_id:, provider:, revision:)
    ProviderCatalogRefresh.new(user_id: user_id, provider: provider, revision: revision).perform
  end
end
