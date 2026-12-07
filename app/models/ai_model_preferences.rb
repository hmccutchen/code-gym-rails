class AiModelPreferences
  RESPONSIBILITIES = CallProfiles::BY_PURPOSE.values.pluck(:responsibility).uniq.freeze
  GENERATION_PURPOSES = %w[generate_exercise retry_section judge_section].freeze

  def self.for(user)
    new(user.ai_model_preferences) unless user.ai_model_preferences.nil?
  end

  def self.generation_targets(user) = self.for(user)&.generation_targets

  def initialize(value)
    shape = value.is_a?(Hash) && (value.keys - %w[default overrides]).empty?
    default = read_target(value["default"]) if shape
    overrides = value["overrides"] if shape
    default = nil unless overrides.nil? || overrides.is_a?(Hash)
    @targets = RESPONSIBILITIES.to_h do |responsibility|
      [ responsibility, overrides.is_a?(Hash) && overrides.key?(responsibility.to_s) ? read_target(overrides[responsibility.to_s]) : default ]
    end.freeze
    freeze
  end

  def inspect = "#<#{self.class.name}>"

  def target_for(responsibility) = @targets.fetch(responsibility)

  def generation_targets
    GENERATION_PURPOSES.map { |purpose| CallProfiles.responsibility_for(purpose) }.uniq
      .to_h { |responsibility| [ responsibility.to_s.freeze, target_for(responsibility) ] }.freeze
  end

  private

  def read_target(target)
    return unless target.is_a?(Hash) && target.size == 2 && target.key?("provider") && target.key?("model")

    provider, model = target.values_at("provider", "model")
    return unless AiProvider.keys.include?(provider) && AiProvider.model_id?(model)

    { "provider" => provider.dup.freeze, "model" => model.dup.freeze }.freeze
  end
end
