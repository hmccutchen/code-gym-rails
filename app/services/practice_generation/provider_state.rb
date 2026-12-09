class PracticeGeneration::ProviderState < Data.define(:targets, :credentials)
  def self.capture(user)
    targets = AiModelPreferences.generation_targets(user)
    providers = targets ? targets.values.filter_map { |target| target&.fetch("provider") }.uniq.sort : [ user.provider ]
    new(targets: targets, credentials: providers.map { |provider| user.provider_credential_identity(provider) }.freeze)
  end

  def draft_provider = targets ? targets["generation"]&.fetch("provider") : credentials.first.first

  def current?(user) = self == self.class.capture(user)

  def validates_result?(user, judged)
    return false unless current?(user) && judged.generation_targets == targets
    return judged.generation_credentials.sort_by(&:first) == credentials if targets
    return false if judged.credential_identity && judged.credential_identity != credentials.first

    judged.generation_credentials.all? { |identity| user.provider_credential_identity(identity.first) == identity }
  end

  def report_failure(user, when_changed: nil, &block)
    if targets.nil? && user.ai_model_preferences.nil?
      return user.report_call_failure(credentials.first, when_key_changed: when_changed, &block)
    end

    return block.call if current?(user)

    when_changed&.call unless user.generation_failed_today?
  end

  def record_success(user)
    user.with_lock { user.record_generation_success! if current?(user) }
  end
end
