module KeyHold
  KINDS = %w[bad_key out_of_credit].freeze
  AFTER = 2
  COVERED_COUNTS = (...AFTER)

  def self.counts?(kind) = KINDS.include?(kind.to_s)

  def self.holds?(failures) = !COVERED_COUNTS.cover?(failures)

  def self.route_for(user, provider:, purpose:)
    identity = { "provider" => provider, "credential_revision" => user.provider_credential_revision(provider),
      "key_saved_at" => user.key_saved_times[provider] }.compact
    targets = AiModelPreferences.generation_targets(user)
    return identity unless targets

    responsibility = CallProfiles.responsibility_for(purpose).to_s if CallProfiles::BY_PURPOSE.key?(purpose)
    target = targets[responsibility]
    return unless target && target.fetch("provider") == provider

    identity.merge("responsibility" => responsibility, "model" => target.fetch("model"))
  end

  def self.current?(user)
    route = user.generation_failure_route || {}
    responsibility = route["responsibility"]
    targets = AiModelPreferences.generation_targets(user)
    return responsibility.nil? unless targets

    provider = route["provider"]
    targets[responsibility] == route.slice("provider", "model") &&
      user.provider_credential_revision(provider) == route["credential_revision"] &&
      user.key_saved_times[provider] == route["key_saved_at"] &&
      user.stored_providers.include?(provider)
  end
end
