class ProviderRoute
  MODEL_ID = %r{\A[a-zA-Z0-9][a-zA-Z0-9_:./-]{0,254}\z}

  def self.build_service(user)
    provider = AiProvider.find(user.provider)
    raise SetupError, "User #{user.id} has no recognized AI provider configured" unless provider
    unless provider.available?
      raise SetupError, "User #{user.id} has the test-only #{provider.provider_key} provider outside a local environment"
    end

    credential = ProviderCredential.for(user)
    provider.new(credential.key).tap do |service|
      service.house_key = credential.house
      service.provider_route = new(user.id, user.provider_credential_identity, credential.house)
    end
  end

  def self.reported_model(value, key:)
    return unless value.is_a?(String) && value.bytesize <= 255 && MODEL_ID.match?(value)
    return if value == key || AiProvider.detect(value)

    value.freeze
  end

  attr_reader :credential_identity

  def initialize(owner_id, credential_identity, house_key)
    @owner_id, @credential_identity, @house_key = owner_id, credential_identity, house_key
    freeze
  end

  def check_owner!(user)
    raise SetupError, "Provider route does not belong to this account" unless user.id == @owner_id
  end

  def current?(key:)
    user = User.uncached { User.active.find_by(id: @owner_id) }
    return false unless user && user.provider_credential_identity == credential_identity

    ProviderCredential.current?(user, key: key, house: @house_key)
  end

  class Attempt < Faraday::Middleware
    def on_request(env)
      context = env.request.context
      return unless context && (current = context[:credential_current])
      raise ProviderError::CredentialChangedError.new(previous_attempt: context[:provider_attempted]) unless current.call

      context[:provider_attempted] = true
    end
  end
end
