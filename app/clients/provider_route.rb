class ProviderRoute
  def self.build_service(user)
    preferences = AiModelPreferences.for(user)
    return build_explicit_service(user, preferences) if preferences

    primary = bind(user, user.provider, active_only: true)
    Operation.new(primary: primary, bindings: {}.freeze, preferences: nil).open(primary)
  end

  def self.build_explicit_service(user, preferences)
    entries = {}
    bindings = AiModelPreferences::RESPONSIBILITIES.to_h do |responsibility|
      target = preferences.target_for(responsibility)
      entries[target] = ProviderModelCatalog.entry_for(user, *target.values_at("provider", "model")) if target && !entries.key?(target)
      [ responsibility, bind_model(user, target, responsibility, entry: entries[target]) ]
    end
    operation = Operation.new(primary: nil, bindings: bindings.freeze, preferences: preferences)
    AiService.new(nil, provider_operation: operation)
  end

  def self.bind(user, provider_key, active_only:, model_route: nil, responsibility: nil)
    provider = AiProvider.find(provider_key)
    raise SetupError, "User #{user.id} has no recognized AI provider configured" unless provider
    unless provider.available?
      raise SetupError, "User #{user.id} has the test-only #{provider.provider_key} provider outside a local environment"
    end

    credential = active_only ? ProviderCredential.for(user) : ProviderCredential.from_saved_key(user, provider_key)
    route = new(user.id, user.provider_credential_identity(provider_key), credential.house, active_only: active_only,
      model_route: model_route, responsibility: responsibility)
    Binding.new(provider: provider, route: route, factory: -> { provider.new(credential.key) },
      verify: -> { route.check_attempt!(key: credential.key, previous_attempt: false) })
  end

  def self.bind_model(user, target, responsibility, entry:)
    return FailedBinding.new(provider: nil, reason: :invalid_target) unless target

    provider_key, model = target.values_at("provider", "model")
    provider = AiProvider.find(provider_key)
    return FailedBinding.new(provider: provider, reason: :invalid_target) unless provider.available?
    return FailedBinding.new(provider: provider, reason: :missing_key) unless user.stored_providers.include?(provider_key)

    controls = ModelCompatibility.usable_route(entry, responsibility)
    unless controls
      status = ModelCompatibility.effective_status(entry)
      reason = status == "compatible" ? :unsupported_responsibility : status.to_sym
      return FailedBinding.new(provider: provider, reason: reason)
    end

    bind(user, provider_key, active_only: false, model_route: normalized_route(model, controls), responsibility: responsibility)
  end

  def self.normalized_route(model, controls)
    controls.deep_transform_values(&:freeze).with_indifferent_access.merge(model: model)
      .tap { |route| route.each_value(&:freeze) }.freeze
  end
  private_class_method :build_explicit_service, :bind, :bind_model, :normalized_route

  def self.reported_model(value, key:)
    return unless AiProvider.model_id?(value)
    return if key.present? && value.include?(key)

    value.freeze
  end

  Binding = Data.define(:provider, :route, :factory, :verify)
  FailedBinding = Data.define(:provider, :reason)

  Operation = Data.define(:primary, :bindings, :preferences) do
    def explicit? = !preferences.nil?

    def open(binding)
      binding.factory.call.tap { |service| service.bind_provider_route(binding.route, self) }
    end

    def alternative_for(purpose, current)
      binding = require_binding!(purpose)
      open(binding) unless binding.route.equal?(current)
    end

    def provider_for(purpose) = binding_for(purpose).provider

    def model_for(purpose) = require_binding!(purpose).route.model_route.fetch(:model)

    def credentials_for(*purposes)
      purposes.filter_map do |purpose|
        binding = binding_for(purpose)
        binding.route.credential_identity if binding.is_a?(Binding)
      end.uniq.freeze
    end

    def judges_review_prose?
      binding = binding_for("judge_review")
      return false unless binding.is_a?(Binding)
      return binding.provider.judges_review_prose? unless explicit?

      binding.provider.explicit_review_prose?(binding.route.model_route)
    end

    def preflight!(*purposes)
      purposes.uniq { |purpose| CallProfiles.responsibility_for(purpose) }.each do |purpose|
        binding = require_binding!(purpose)
        binding.verify.call
      rescue ProviderError => error
        error.provider = binding.provider.provider_key
        error.purpose = purpose
        raise
      end
    end

    private

    def require_binding!(purpose)
      binding = binding_for(purpose)
      return binding if binding.is_a?(Binding)

      raise SetupError::ModelRoute.new(provider: binding.provider&.provider_key, purpose: purpose, reason: binding.reason)
    end

    def binding_for(purpose) = bindings.fetch(CallProfiles.responsibility_for(purpose), primary)
  end

  attr_reader :credential_identity, :house_key, :model_route

  def initialize(owner_id, credential_identity, house_key, active_only:, model_route:, responsibility:)
    @owner_id, @credential_identity, @house_key = owner_id, credential_identity, house_key
    @active_only, @model_route, @responsibility = active_only, model_route, responsibility
    freeze
  end

  def inspect = "#<#{self.class.name}>"

  def check_owner!(user)
    raise SetupError, "Provider route does not belong to this account" unless user.id == @owner_id
  end

  def check_attempt!(key:, previous_attempt:)
    User.uncached do
      user = User.active.find_by(id: @owner_id)
      provider = credential_identity.first
      unless current_credential?(user, provider, key)
        raise ProviderError::CredentialChangedError.new(previous_attempt:)
      end
      if model_route && !current_model?(user, provider)
        raise ProviderError::ModelRouteChangedError.new(previous_attempt:)
      end
    end
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed, ActiveRecord::QueryCanceled
    raise ProviderError::CredentialCheckError.new(previous_attempt:), cause: nil
  end

  def note_model_denial!(user)
    ProviderModelCatalog.mark_unavailable!(user, credential_identity.first, model_route.fetch(:model),
      credential_revision: credential_identity[1])
  rescue ActiveRecord::ActiveRecordError => error
    Rails.logger.warn("[model_denial_not_saved] user_id=#{user.id} error=#{error.class}")
  end

  private

  def current_credential?(user, provider, key)
    user && user.provider_credential_identity(provider) == credential_identity &&
      (!@active_only || user.provider == provider) && ProviderCredential.current?(user, provider: provider, key: key, house: house_key)
  end

  def current_model?(user, provider)
    model = model_route.fetch(:model)
    entry = ProviderModelCatalog.entry_for(user, provider, model)
    controls = ModelCompatibility.usable_route(entry, @responsibility)
    controls && controls == model_route.except(:model)
  end

  class Attempt < Faraday::Middleware
    def on_request(env)
      context = env.request.context
      return unless context && (verify = context[:verify_provider_attempt])

      verify.call(context[:provider_attempted])
      context[:provider_attempted] = true
    end
  end
end
