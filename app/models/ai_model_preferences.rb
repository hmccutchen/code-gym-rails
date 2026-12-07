class AiModelPreferences
  RESPONSIBILITIES = CallProfiles::BY_PURPOSE.values.pluck(:responsibility).uniq.freeze
  GENERATION_PURPOSES = %w[generate_exercise retry_section judge_section].freeze

  def self.for(user)
    new(user.ai_model_preferences) unless user.ai_model_preferences.nil?
  end

  def self.generation_targets(user) = self.for(user)&.generation_targets

  def self.baseline(user)
    active_provider = user.provider if user.ai_model_preferences.nil?
    credentials = user.stored_providers.map { |provider| user.provider_credential_identity(provider) }
    state = [ "AI model preferences", user.id, user.ai_model_preferences, active_provider, credentials ]
    OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, state.to_json)
  end

  def self.control_value(target) = target&.values_at("provider", "model")&.join(":")

  def self.target_from_control(value)
    return unless value.is_a?(String)

    provider, model = value.split(":", 2)
    read_target("provider" => provider, "model" => model)
  end

  def self.read_target(target)
    return unless target.is_a?(Hash) && target.size == 2 && target.key?("provider") && target.key?("model")

    provider, model = target.values_at("provider", "model")
    return unless AiProvider.keys.include?(provider) && AiProvider.model_id?(model)

    { "provider" => provider.dup.freeze, "model" => model.dup.freeze }.freeze
  end

  attr_reader :default_target

  def initialize(value)
    shape = value.is_a?(Hash) && (value.keys - %w[default overrides]).empty?
    overrides = value["overrides"] if shape
    @default_target = self.class.read_target(value["default"]) if shape && (overrides.nil? || overrides.is_a?(Hash))
    @override_targets = RESPONSIBILITIES.filter_map do |responsibility|
      [ responsibility, self.class.read_target(overrides[responsibility.to_s]) ] if overrides.is_a?(Hash) && overrides.key?(responsibility.to_s)
    end.to_h.freeze
    freeze
  end

  def inspect = "#<#{self.class.name}>"

  def target_for(responsibility)
    raise KeyError, "Unknown AI responsibility" unless RESPONSIBILITIES.include?(responsibility)

    @override_targets.fetch(responsibility, default_target)
  end

  def override_target_for(responsibility) = @override_targets[responsibility]

  def generation_targets
    GENERATION_PURPOSES.map { |purpose| CallProfiles.responsibility_for(purpose) }.uniq
      .to_h { |responsibility| [ responsibility.to_s.freeze, target_for(responsibility) ] }.freeze
  end
end
