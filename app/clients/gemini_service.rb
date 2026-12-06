# Design notes: docs/code-notes/app/clients/gemini_service.md
class GeminiService < AiService
  API_URL = "https://generativelanguage.googleapis.com/v1beta/interactions"
  MODELS_URL = "https://generativelanguage.googleapis.com/v1beta/models"

  def self.provider_key = "gemini"
  def self.model_compatibility = ModelCompatibility::Gemini

  def self.quota_day_zone = "America/Los_Angeles"

  def self.daily_quota_reset_at(failed_at) = quota_day(failed_at).end
  def self.key_pattern = /\A(AIza|AQ\.)/

  DEFAULT_ROUTE = { model: "gemini-3.5-flash" }.freeze
  MODEL_FOR_PURPOSE = {
    "generate_exercise" => DEFAULT_ROUTE,
    "retry_section"     => DEFAULT_ROUTE
  }.freeze

  MINIMAL_THINKING_LEVEL = "minimal".freeze

  RETRY_OPTIONS = retry_options(retry_statuses: [ 429, 500, 502, 503, 504 ])

  def self.invalid_key_error?(error)
    error_details(error, "ErrorInfo").any? { |detail| detail["reason"] == "API_KEY_INVALID" }
  end

  def self.error_details(error, type)
    return [] unless error.is_a?(Hash)

    Array(error["details"]).select { |detail| detail.is_a?(Hash) && detail["@type"].to_s.end_with?(type) }
  end

  private

  def provider_name = "Gemini"

  def request_body(request)
    route = route_for(request.purpose)
    body = {
      model:              route[:model],
      system_instruction: request.system,
      input:              interaction_input(request),
      store:              false
    }
    # The cap and minimal thinking go together under generation_config; the API ignores a top-level max_output_tokens.
    if request.max_tokens
      thinking = explicit_model_route ? route[:thinking_level] : MINIMAL_THINKING_LEVEL
      body[:generation_config] = { max_output_tokens: request.max_tokens, thinking_level: thinking }.compact
    end
    body[:response_format] = json_format(request.response_schema) if request.response_schema
    body
  end

  def interaction_input(request)
    return flatten_history(request.history, request.prompt) unless explicit_model_route && request.history.any?

    history = request.history.map do |turn|
      type = turn.fetch(:role) == "assistant" ? "model_output" : "user_input"
      text_step(type, turn.fetch(:content))
    end
    history << text_step("user_input", request.prompt)
  end

  def text_step(type, text) = { type: type, content: [ { type: "text", text: text } ] }

  def read_result(parsed, request)
    usage  = read_usage(parsed, request.purpose)
    status = parsed["status"]
    return unfinished_reply(usage, status, sensitive: request.sensitive?) if status && FINISHED_STATUSES.exclude?(status)

    text_parts = model_output_parts(parsed).select { |c| c["type"] == "text" }
    usage.merge(text: joined_text(text_parts), truncated: parsed["status"] == "incomplete")
  end

  def model_output_parts(parsed)
    model_output = object_list(parsed, "steps").find { |step| step["type"] == "model_output" }
    model_output ? object_list(model_output, "content") : []
  end

  def read_usage(parsed, purpose)
    counts = UsageCounts.new(self.class)
    usage = counts.object(parsed, "usage", required: true)
    cached_tokens = counts.count(usage, "total_cached_tokens")
    counts.mark(
      input_tokens:       counts.uncached(counts.count(usage, "total_input_tokens", required: true), cached_tokens, field: "total_input_tokens"),
      output_tokens:      counts.sum(counts.count(usage, "total_output_tokens", required: true), counts.count(usage, "total_thought_tokens"),
                                     field: "total_output_tokens"),
      model:              routed_model(purpose),
      cache_read_tokens:  cached_tokens,
      cache_write_tokens: 0
    )
  end

  # An invalid key arrives as a 400 with API_KEY_INVALID; never log these bodies, since they can echo the key.
  def raise_for_status(resp, sensitive: false)
    raise_if_key_rejected("Google", resp.status)
    error = error_envelope(resp.body)
    raise_if_key_invalid(error, resp.status)

    if resp.status == 429
      raise ProviderError::RateLimitError.new("Gemini API error 429", http_status: 429,
                                              quota_id: safe_quota_id(quota_id_from(error), sensitive: sensitive), retry_after: retry_delay_from(resp, error))
    end

    raise provider_http_error(resp, error, sensitive: sensitive)
  end

  def raise_if_key_invalid(error, status)
    return unless self.class.invalid_key_error?(error)

    Rails.logger.error("Google authentication failed (HTTP #{status}, API_KEY_INVALID)")
    raise ProviderError::AuthenticationError.new("Google rejected your API key or its permissions. Check it in Settings.",
                                                 http_status: status)
  end

  # The daily violation decides the wait, so it wins over a per-minute one beside it.
  def quota_id_from(error)
    ids = self.class.error_details(error, "QuotaFailure").flat_map { |detail| Array(detail["violations"]) }
                                              .filter_map { |violation| violation["quotaId"] if violation.is_a?(Hash) }
    ids.find { |id| id.match?(ProviderFailure::DAILY_QUOTA_PATTERN) } || ids.first
  end

  def retry_delay_from(resp, error)
    delay = self.class.error_details(error, "RetryInfo").filter_map { |detail| detail["retryDelay"] }.first.to_s
    return delay.to_f.ceil if delay.match?(/\A\d+(\.\d+)?s\z/)

    retry_after_seconds(resp)
  end

  def routed_model(purpose) = route_for(purpose)[:model]

  def route_for(purpose)
    explicit_model_route || MODEL_FOR_PURPOSE.fetch(purpose, DEFAULT_ROUTE)
  end

  def json_format(schema)
    { type: "text", mime_type: "application/json", schema: schema }
  end

  def key_rejected?(response) = super || self.class.invalid_key_error?(error_envelope(response.body))

  def auth_headers = { "x-goog-api-key" => @api_key }

  def build_connection = provider_connection(RETRY_OPTIONS, auth_headers)
end
