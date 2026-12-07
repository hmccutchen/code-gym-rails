# Design notes: docs/code-notes/app/models/provider_model_catalog.md
class ProviderModelCatalog < ApplicationRecord
  belongs_to :user
  self.filter_attributes += %i[entries]

  WORKING = %w[queued refreshing].freeze
  CLAIM_WINDOW = 10.minutes
  FRESH_FOR = 1.day
  MANUAL_COOLDOWN = 2.minutes
  AUTOMATIC_COOLDOWN = 1.hour

  scope :stale, ->(now) {
    where("last_success_at IS NULL OR last_success_at <= ? OR refresh_status IS DISTINCT FROM 'ready'", now - FRESH_FOR)
  }
  scope :due_for_refresh, ->(now) { stale(now).where(last_attempt_at: [ nil, ..(now - AUTOMATIC_COOLDOWN) ]) }

  def self.owners_missing_catalogs(users, providers)
    users.where(<<~SQL.squish, providers)
      EXISTS (
        SELECT 1 FROM unnest(ARRAY[?]::varchar[]) AS saved(provider)
        WHERE (saved.provider = users.provider OR jsonb_exists(users.provider_credential_revisions, saved.provider))
          AND NOT EXISTS (
            SELECT 1 FROM provider_model_catalogs catalog WHERE catalog.user_id = users.id AND catalog.provider = saved.provider
          )
      )
    SQL
  end

  def self.for_connection(user, provider)
    revision = user.provider_credential_revision(provider)
    return if user.anonymized? || revision.blank?

    find_by(user_id: user.id, provider: provider, credential_revision: revision)
  end

  def self.entry_for(user, provider, model)
    for_connection(user, provider)&.entries.to_a.find { |entry| entry["id"] == model }
  end

  def self.discard_outdated!(user, provider:)
    relation = user.provider_model_catalogs.where(provider: provider)
    revision = user.provider_credential_revision(provider)
    relation = relation.where.not(credential_revision: revision) if revision.present?
    relation.delete_all
  end

  def self.mark_unavailable!(user, provider, model, credential_revision:)
    User.transaction do
      owner = User.active.lock.find_by(id: user.id)
      next unless owner && owner.provider_credential_revision(provider) == credential_revision

      lock.find_by(user_id: owner.id, provider: provider, credential_revision: credential_revision)&.mark_unavailable!(model)
    end
  end

  def reserve_refresh!(manual:, now:)
    return :busy if WORKING.include?(refresh_status) && last_attempt_at && last_attempt_at > now - CLAIM_WINDOW
    return :current if !manual && persisted? && !self.class.stale(now).exists?(id: id)

    cooldown = manual ? MANUAL_COOLDOWN : AUTOMATIC_COOLDOWN
    return :cooldown if last_attempt_at && last_attempt_at > now - cooldown

    update!(refresh_status: "queued", refresh_claim: nil, last_attempt_at: now)
    :queued
  end

  def claim_refresh!(now:)
    return unless refresh_status == "queued"

    token = SecureRandom.uuid
    update!(refresh_claim: token, refresh_status: "refreshing", last_attempt_at: now)
    token
  end

  def finish_refresh!(category, now:, snapshot: nil)
    attributes = { refresh_status: category, refresh_claim: nil }
    attributes.merge!(entries: snapshot, last_success_at: now) unless snapshot.nil?
    update!(**attributes)
  end

  def mark_unavailable!(model)
    previous = entries.to_a.find { |entry| entry["id"] == model }
    return if !previous || ModelCompatibility.effective_status(previous) == "retired"

    updated = previous.merge("status" => "unavailable", "reason" => "access_denied", "routes" => {})
    update!(entries: entries.map { |entry| entry.equal?(previous) ? updated : entry },
      refresh_status: refresh_status == "queued" ? "queued" : "model_unavailable", refresh_claim: nil)
  end
end
