# Design notes: docs/code-notes/app/clients/claude_service.md
class ClaudeService < AiService
  API_URL = "https://api.anthropic.com/v1/messages"
  MODELS_URL = "https://api.anthropic.com/v1/models"

  def self.provider_key = "anthropic"
  def self.key_pattern = /\Ask-ant-/
  def self.model_compatibility = ModelCompatibility::Claude

  def self.judges_review_prose? = true

  DEFAULT_ROUTE = { model: "claude-sonnet-5-5", effort: "high" }.freeze
  MODEL_FOR_PURPOSE = {
    "generate_exercise" => { model: "claude-opus-5-5", effort: "medium" },
    "judge_section"     => { model: "claude-sonnet-5-5", effort: "high" },
    "judge_review"      => { model: "claude-sonnet-5-5", effort: "high" }
  }.then { |routes| routes.merge("retry_section" => routes.fetch("generate_exercise")) }.freeze

  def self.approved_explicit_prose_controls(model)
    route = MODEL_FOR_PURPOSE.fetch("judge_review")
    return unless model == route.fetch(:model)

    { "effort" => route.fetch(:effort), "thinking" => THINKING_OFF.fetch(model).stringify_keys }
  end

  def self.explicit_review_prose?(route)
    route.except(:model) == approved_explicit_prose_controls(route.fetch(:model))
  end

  def self.prices_usage? = true

  PRICE_PER_MILLION = {
    "claude-opus-5-5"   => Price.new(input: 4, output: 20, cache_write: 5, cache_read: 0.2, checked_on: Date.new(2026, 10, 6)),
    "claude-sonnet-5-5" => Price.new(input: 2, output: 10, cache_write: 2.5, cache_read: 0.2, checked_on: Date.new(2026, 10, 6)),
    "claude-haiku-4-5"  => Price.new(input: 1, output: 5, cache_write: 1.25, cache_read: 0.1, checked_on: Date.new(2026, 10, 6))
  }.freeze

  # Sonnet 5.5 rejects "disabled" with a 400; Opus 5.5 has no off setting, so a capped call routed to it raises.
  THINKING_OFF = {
    "claude-sonnet-5-5" => { type: "between_tools" },
    "claude-haiku-4-5"  => { type: "disabled" }
  }.freeze

  # Must clear a full-day review plus default thinking, which max_tokens caps too; 2500 once truncated reviews mid-string.
  MAX_TOKENS = 16_000

  RETRY_OPTIONS = retry_options(retry_statuses: [ 429, 500, 502, 503, 504, 529 ])

  private

  def provider_name = "Claude"

  def request_body(request)
    route = route_for(request.purpose)
    body = {
      model:      route[:model],
      max_tokens: request.max_tokens || MAX_TOKENS,
      system:     request.cache_system ? [ { type: "text", text: request.system, cache_control: { type: "ephemeral" } } ] : request.system,
      messages:   request.history.map { |turn| { role: turn[:role], content: turn[:content] } } +
                  [ { role: "user", content: request.prompt } ]
    }
    thinking = explicit_model_route ? route[:thinking] : thinking_off_for(route[:model]) if request.max_tokens
    body[:thinking] = thinking if thinking
    output_config = { effort: route[:effort], format: json_format(request.response_schema) }.compact
    body[:output_config] = output_config if output_config.any?
    body
  end

  def read_result(parsed, request)
    # A leading thinking block means the text block is not reliably content[0].
    text_block = object_list(parsed, "content").find { |block| block["type"] == "text" }

    read_usage(parsed, request.purpose).merge(
      text:      text_block && string_field(text_block, "text"),
      truncated: parsed["stop_reason"] == "max_tokens",
      refusal:   refusal_category(parsed)
    )
  end

  def read_usage(parsed, purpose)
    counts = UsageCounts.new(self.class)
    usage = counts.object(parsed, "usage", required: true)
    counts.mark(
      input_tokens:       counts.count(usage, "input_tokens", required: true),
      output_tokens:      counts.count(usage, "output_tokens", required: true),
      model:              routed_model(purpose),
      cache_read_tokens:  counts.count(usage, "cache_read_input_tokens"),
      cache_write_tokens: counts.count(usage, "cache_creation_input_tokens")
    )
  end

  SPEND_LIMIT_MESSAGE = /\A(You have reached your specified|Your credit balance)/
  ENFORCED_SPEND_LIMIT = "enforced_spend_limit_reached".freeze

  RATE_LIMIT_FAMILIES = %w[requests input-tokens output-tokens tokens].freeze

  def raise_for_status(resp, sensitive: false)
    raise_if_key_rejected("Anthropic", resp.status)
    error = error_envelope(resp.body)
    raise_if_out_of_credit(error, resp.status)

    case resp.status
    when 429
      raise ProviderError::RateLimitError.new("Claude API error 429", http_status: 429,
                                              quota_id: safe_quota_id(quota_id_from(resp, error), sensitive: sensitive), retry_after: retry_after_seconds(resp))
    when 529
      raise ProviderError::RateLimitError.new("Claude API error 529", http_status: 529, quota_id: "overloaded_error")
    end

    raise provider_http_error(resp, error, sensitive: sensitive)
  end

  def raise_if_out_of_credit(error, status)
    out_of_credit = status == 402 ||
                    (status == 400 && error["message"].to_s.match?(SPEND_LIMIT_MESSAGE)) ||
                    (status == 429 && spend_limit_details?(error["details"]))
    return unless out_of_credit

    Rails.logger.warn("Anthropic reports the account is out of credit or over its spend limit (HTTP #{status})")
    raise ProviderError::BillingError.new("Anthropic reports the account is out of credit or over its spend limit",
                                          http_status: status)
  end

  def spend_limit_details?(details)
    details.is_a?(Hash) && details["error_code"] == ENFORCED_SPEND_LIMIT
  end

  def quota_id_from(resp, error)
    family = RATE_LIMIT_FAMILIES.find { |name| resp.headers["anthropic-ratelimit-#{name}-remaining"].to_s == "0" }
    family ? "anthropic-ratelimit-#{family}" : error["type"].presence || "rate_limit_error"
  end

  def routed_model(purpose) = route_for(purpose)[:model]

  def json_format(schema)
    { type: "json_schema", schema: schema } if schema
  end

  def route_for(purpose)
    explicit_model_route || MODEL_FOR_PURPOSE.fetch(purpose, DEFAULT_ROUTE)
  end

  def thinking_off_for(model)
    THINKING_OFF.fetch(model) { raise ProviderError::UnsupportedRouteError, "#{model} has no thinking-off setting, so it cannot take a capped call" }
  end

  def refusal_category(parsed)
    return nil unless parsed["stop_reason"] == "refusal"

    category = object_field(parsed, "stop_details")["category"]
    category.is_a?(String) ? category : "unspecified"
  end

  def auth_headers = { "x-api-key" => @api_key, "anthropic-version" => "2023-06-01" }

  def build_connection = provider_connection(RETRY_OPTIONS, auth_headers)
end
