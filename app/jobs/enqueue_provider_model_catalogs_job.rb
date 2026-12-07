class EnqueueProviderModelCatalogsJob < ApplicationJob
  queue_as :default

  BATCH_SIZE = 15
  SLOT_MINUTES = 15
  SLOTS_PER_HOUR = 60 / SLOT_MINUTES

  def perform
    now = Time.current
    providers = ModelDiscovery.providers
    users = User.active.where(provider: providers).where.not(api_keys: nil)
      .where("mod(users.id, ?) = ?", SLOTS_PER_HOUR, now.min / SLOT_MINUTES)
    bootstrap = ProviderModelCatalog.owners_missing_catalogs(users, providers).order(:id).limit(BATCH_SIZE).ids
    refreshing = ProviderModelCatalog.due_for_refresh(now).where(user_id: users.select(:id)).group(:user_id)
      .order(Arel.sql("MIN(last_attempt_at) ASC NULLS FIRST"), :user_id).limit(BATCH_SIZE).pluck(:user_id)
    users.where(id: bootstrap | refreshing).each do |user|
      ProviderCatalogRefresh.providers_for(user).each do |provider|
        RefreshProviderModelCatalogJob.request(user_id: user.id, provider: provider)
      end
    end
  end
end
