class ProviderRoute
  MODEL_ID = %r{\A[a-zA-Z0-9][a-zA-Z0-9_:./-]{0,254}\z}

  def self.build_service(user, responsibility_providers: {})
    primary = bind(user, user.provider, active_only: true)
    overrides = responsibility_providers.transform_values { |provider| bind(user, provider, active_only: false) }.freeze
    Operation.new(primary: primary, overrides: overrides).open(primary)
  end

  def self.bind(user, provider_key, active_only:)
    provider = AiProvider.find(provider_key)
    raise SetupError, "User #{user.id} has no recognized AI provider configured" unless provider
    unless provider.available?
      raise SetupError, "User #{user.id} has the test-only #{provider.provider_key} provider outside a local environment"
    end

    credential = active_only ? ProviderCredential.for(user) : ProviderCredential.from_saved_key(user, provider_key)
    route = new(user.id, user.provider_credential_identity(provider_key), credential.house, active_only: active_only)
    Binding.new(provider: provider, route: route, factory: -> { provider.new(credential.key) })
  end
  private_class_method :bind

  def self.reported_model(value, key:)
    return unless value.is_a?(String) && value.bytesize <= 255 && MODEL_ID.match?(value)
    return if key.present? && value.include?(key)
    return if AiProvider.detect(value)

    value.freeze
  end

  Binding = Data.define(:provider, :route, :factory)

  Operation = Data.define(:primary, :overrides) do
    def open(binding)
      binding.factory.call.tap { |service| service.bind_provider_route(binding.route, self) }
    end

    def alternative_for(purpose, current)
      binding = binding_for(purpose)
      open(binding) unless binding.route.equal?(current)
    end

    def provider_for(purpose) = binding_for(purpose).provider

    def credentials_for(*purposes)
      purposes.map { |purpose| binding_for(purpose).route.credential_identity }.uniq.freeze
    end

    private

    def binding_for(purpose) = overrides.fetch(CallProfiles.responsibility_for(purpose), primary)
  end

  attr_reader :credential_identity, :house_key

  def initialize(owner_id, credential_identity, house_key, active_only:)
    @owner_id, @credential_identity, @house_key = owner_id, credential_identity, house_key
    @active_only = active_only
    freeze
  end

  def check_owner!(user)
    raise SetupError, "Provider route does not belong to this account" unless user.id == @owner_id
  end

  def current?(key:)
    user = User.uncached { User.active.find_by(id: @owner_id) }
    provider = credential_identity.first
    return false unless user && user.provider_credential_identity(provider) == credential_identity
    return false if @active_only && user.provider != provider

    ProviderCredential.current?(user, provider: provider, key: key, house: house_key)
  end

  class Attempt < Faraday::Middleware
    def on_request(env)
      context = env.request.context
      return unless context && (current = context[:credential_current])
      raise ProviderError::CredentialChangedError.new(previous_attempt: context[:provider_attempted]) unless verified?(current, context)

      context[:provider_attempted] = true
    end

    private

    def verified?(current, context)
      current.call
    rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed, ActiveRecord::QueryCanceled
      raise ProviderError::CredentialCheckError.new(previous_attempt: context[:provider_attempted]), cause: nil
    end
  end
end
