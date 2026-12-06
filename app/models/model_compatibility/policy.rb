class ModelCompatibility::Policy
  MIN_INPUT_TOKENS = 64_000
  MIN_UNCAPPED_OUTPUT_TOKENS = 16_000
  PURPOSES_BY_RESPONSIBILITY = CallProfiles::BY_PURPOSE.keys.group_by { |purpose| CallProfiles.responsibility_for(purpose).to_s }.freeze

  def initialize(adapter, native, public_evidence, endpoint)
    @adapter = adapter
    @native = native
    @public = public_evidence
    @endpoint = endpoint
  end

  def project
    details = lifecycle
    return details.merge(result("retired", "retired")) if @native["lifecycle"] == "retired"

    details.merge(compatibility)
  end

  private

  def compatibility
    return result("incompatible", "non_text") if non_text?
    return result("incompatible", "endpoint_unsupported") if supports_endpoint? == false
    return result("unverified", "endpoint_unverified") unless supports_endpoint?
    return result("unverified", "text_output_unverified") unless text?
    return result("unverified", "token_limits_unverified") unless input_tokens && output_tokens
    return result("incompatible", "token_limits") if input_tokens < MIN_INPUT_TOKENS

    routes = PURPOSES_BY_RESPONSIBILITY.filter_map do |responsibility, purposes|
      controls = eligible_controls(responsibility, purposes)
      [ responsibility, controls ] if controls
    end.to_h
    return result("compatible", "limited_responsibilities", routes) if routes.present? && routes.size < PURPOSES_BY_RESPONSIBILITY.size
    return result("compatible", nil, routes) if routes.present?

    result("unverified", "unsupported_responsibilities")
  end

  def result(status, reason, routes = {})
    { "status" => status, "reason" => reason, "routes" => routes }.compact
  end

  def eligible_controls(responsibility, purposes)
    caps = purposes.map { |purpose| CallProfiles.fetch(purpose)[:max_tokens] }
    return if caps.map { |cap| cap || MIN_UNCAPPED_OUTPUT_TOKENS }.max > output_tokens
    return if purposes.any? { |purpose| CallProfiles.requires_response_schema_for?(purpose) } && !supports_schema?

    controls_for(responsibility, capped: caps.any?)
  end

  def non_text?
    modalities.any? { |known| known.present? && !known.include?("text") }
  end

  def text?
    inputs, outputs = modalities
    inputs&.include?("text") && outputs == [ "text" ]
  end

  def modalities = @public.values_at("input_modalities", "output_modalities")

  def input_tokens
    return @native["max_input_tokens"] if @native["max_input_tokens"]

    @public["context_window"] - MIN_UNCAPPED_OUTPUT_TOKENS if @public["context_window"]
  end

  def output_tokens = @native["max_output_tokens"] || @public["max_output_tokens"]

  def lifecycle
    native_lifecycle = @native["lifecycle"]
    retired = native_lifecycle == "retired"
    deprecated = native_lifecycle ? native_lifecycle == "deprecated" : @public["deprecated"] == true
    { "deprecated" => deprecated || retired, "deprecated_at" => @native["deprecated_at"], "shutdown_at" => @native["shutdown_at"] }.compact
  end

  def supports_endpoint? = @endpoint

  def supports_schema? = Array(@public["capabilities"]).include?("structured_output")

  def reasoning_levels
    Array(@public["reasoning_options"]).select { |option| option["type"] == "effort" }.flat_map { |option| Array(option["values"]) }
  end
end
