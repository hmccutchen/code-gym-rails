class ModelCompatibility::Gemini < ModelCompatibility::Policy
  JUDGE_FORMAT = "interactions_json_schema".freeze
  NON_GENERATIVE_METHODS = %w[embedContent countTextTokens countTokens batchEmbedContents asyncBatchEmbedContent].freeze

  private

  def supports_endpoint?
    methods = Array(@native["supported_generation_methods"])
    return false if methods.any? && (methods - NON_GENERATIVE_METHODS).empty?

    super
  end

  def supports_schema? = @format == JUDGE_FORMAT

  def controls_for(_responsibility, capped:)
    return {} if !capped || @native["thinking"] == false
    { "thinking_level" => "minimal" } if reasoning_levels.include?("minimal")
  end
end
