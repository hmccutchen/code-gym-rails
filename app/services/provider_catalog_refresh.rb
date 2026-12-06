# Design notes: docs/code-notes/app/models/provider_model_catalog.md
class ProviderCatalogRefresh
  class Superseded < StandardError; end

  def self.providers_for(user) = user.stored_providers & ModelDiscovery.providers

  def self.request(user_id:, provider:, manual:, &enqueue)
    refresh = new(user_id: user_id, provider: provider)
    refresh.request(manual: manual, &enqueue)
  end

  def initialize(user_id:, provider:, revision: nil)
    @user_id, @provider, @revision = user_id, provider, revision
  end

  def request(manual:, &enqueue)
    result = with_owner do |owner|
      revision = owner.ensure_provider_credential_revision!(@provider)
      catalog = catalog_for_request(owner, revision)
      result = catalog.reserve_refresh!(manual: manual, now: Time.current)
      if result == :queued
        @revision = revision
        @reserved_at = catalog.last_attempt_at
      end
      result
    end
    return result || :missing_connection unless result == :queued

    ActiveRecord.after_all_transactions_commit { result = enqueue_reserved(enqueue) }
    result
  end

  def perform
    return if @revision.blank?

    owner, token = claim
    return unless token

    @identity, @claim = owner.provider_credential_identity(@provider), token
    native = ModelDiscovery.list(provider: @provider, api_key: owner.api_keys.fetch(@provider)) { verify_claim! }
    verify_claim!
    public_entries = ModelDiscovery::PublicCatalog.entries&.fetch(@provider, {})
    endpoint_entries = ModelDiscovery::EndpointEvidence.entries(@provider)
    format_entries = ModelDiscovery::FormatEvidence.entries(@provider)
    publish("ready") do |catalog, current_owner|
      ModelCompatibility.snapshot(@provider, native, public_entries: public_entries,
        endpoint_entries: endpoint_entries, format_entries: format_entries, previous_entries: catalog.entries.to_a, keep_ids: selected_ids(current_owner))
    end
  rescue Superseded
    nil
  rescue ModelDiscovery::Error => error
    publish(error.category)
  end

  private

  def catalog_for_request(owner, revision)
    catalog = owner.provider_model_catalogs.lock.find_by(provider: @provider, credential_revision: revision)
    return catalog if catalog

    ProviderModelCatalog.discard_outdated!(owner, provider: @provider)
    owner.provider_model_catalogs.build(provider: @provider, credential_revision: revision)
  end

  def selected_ids(owner)
    preferences = AiModelPreferences.for(owner)
    return [] unless preferences

    AiModelPreferences::RESPONSIBILITIES.filter_map do |responsibility|
      target = preferences.target_for(responsibility)
      target.fetch("model") if target && target.fetch("provider") == @provider
    end.uniq
  end

  def claim
    with_owner do |owner|
      catalog = owner.provider_model_catalogs.lock.find_by(provider: @provider, credential_revision: @revision)
      [ owner, catalog&.claim_refresh!(now: Time.current) ]
    end
  end

  def verify_claim!
    current = User.uncached do
      user = User.active.find_by(id: @user_id)
      user&.provider_credential_identity(@provider) == @identity &&
        ProviderModelCatalog.exists?(user_id: @user_id, provider: @provider, credential_revision: @revision, refresh_claim: @claim)
    end
    raise Superseded unless current
  end

  def publish(category)
    with_owner do |owner|
      next unless owner.provider_credential_identity(@provider) == @identity

      catalog = owner.provider_model_catalogs.lock.find_by(provider: @provider, credential_revision: @revision, refresh_claim: @claim)
      next unless catalog

      snapshot = yield catalog, owner if block_given?
      catalog.finish_refresh!(category, now: Time.current, snapshot: snapshot)
    end
  end

  def enqueue_reserved(enqueue)
    queued = begin
      enqueue.call(user_id: @user_id, provider: @provider, revision: @revision)
    rescue StandardError => error
      Rails.logger.warn("[provider_catalog_enqueue_failed] user=#{@user_id} error=#{error.class}")
      false
    end
    queued ? :queued : fail_reservation
  end

  def fail_reservation
    with_owner do |owner|
      catalog = owner.provider_model_catalogs.lock.find_by(provider: @provider, credential_revision: @revision,
        refresh_status: "queued", last_attempt_at: @reserved_at)
      catalog&.finish_refresh!("temporary", now: Time.current)
    end
    :temporary_failure
  end

  def with_owner
    User.uncached do
      User.transaction do
        owner = User.active.lock.find_by(id: @user_id)
        next unless owner && self.class.providers_for(owner).include?(@provider)
        next if @revision && owner.provider_credential_revision(@provider) != @revision

        yield owner
      end
    end
  end
end
