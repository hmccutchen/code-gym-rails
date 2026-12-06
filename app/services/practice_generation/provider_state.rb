class PracticeGeneration::ProviderState < Data.define(:targets, :credentials)
  def self.capture(user)
    targets = AiModelPreferences.generation_targets(user)
    providers = targets ? targets.values.filter_map { |target| target&.fetch("provider") }.uniq.sort : [ user.provider ]
    new(targets: targets, credentials: providers.map { |provider| user.provider_credential_identity(provider) }.freeze)
  end

  def draft_provider = targets ? targets["generation"]&.fetch("provider") : credentials.first.first

  def current?(user) = self == self.class.capture(user)

  def report_failure(user, when_changed: nil, &block)
    return user.report_call_failure(credentials.first, when_key_changed: when_changed, &block) unless targets

    return block.call if current?(user)

    when_changed&.call unless user.generation_failed_today?
  end

  def record_success(user)
    user.with_lock { user.record_generation_success! if current?(user) }
  end
end
