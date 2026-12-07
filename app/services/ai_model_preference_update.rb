class AiModelPreferenceUpdate
  def self.call(user_id:, baseline: nil, default: nil, overrides: {}, reset: nil)
    User.uncached do
      User.transaction do
        user = User.active.lock.find_by(id: user_id)
        next :deleted unless user
        next :stale unless baseline.is_a?(String) && ActiveSupport::SecurityUtils.secure_compare(AiModelPreferences.baseline(user), baseline)

        new(user).update(default: default, overrides: overrides, reset: reset)
      end
    end
  end

  private_class_method :new

  def initialize(user)
    @user = user
  end

  def update(default:, overrides:, reset:)
    return save(nil) if reset == "1"
    return :invalid unless reset.nil?

    default_target = AiModelPreferences.target_from_control(default)
    override_targets = parse_overrides(overrides)
    return :invalid unless default_target && override_targets

    preferences = { "default" => default_target }
    preferences["overrides"] = override_targets if override_targets.present?
    return :unavailable unless available?(AiModelPreferences.new(preferences))

    save(preferences)
  end

  private

  def parse_overrides(overrides)
    return unless overrides.is_a?(Hash) && (overrides.keys - AiModelPreferences::RESPONSIBILITIES.map(&:to_s)).empty?

    overrides.each_with_object({}) do |(responsibility, value), targets|
      next if value == ""

      target = AiModelPreferences.target_from_control(value)
      return unless target

      targets[responsibility] = target
    end
  end

  def available?(preferences)
    entries = {}
    default = preferences.default_target
    entries[default] = entry_for(default)
    return false if ModelCompatibility.available_responsibilities(entries.fetch(default)).empty?

    AiModelPreferences::RESPONSIBILITIES.all? do |responsibility|
      target = preferences.target_for(responsibility)
      entries[target] = entry_for(target) unless entries.key?(target)
      ModelCompatibility.usable_route(entries.fetch(target), responsibility)
    end
  end

  def entry_for(target)
    provider, model = target.values_at("provider", "model")
    return unless @user.stored_providers.include?(provider) && AiProvider.find(provider).available?

    ProviderModelCatalog.entry_for(@user, provider, model)
  end

  def save(preferences)
    return :unchanged if @user.ai_model_preferences == preferences

    @user.save_ai_model_preferences!(preferences)
    :saved
  end
end
