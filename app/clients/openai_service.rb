class OpenaiService < AiService
  API_URL = "https://api.openai.com/v1/responses"
  MODELS_URL = "https://api.openai.com/v1/models"

  def self.provider_key = "openai"
  def self.model_compatibility = ModelCompatibility::Openai

  # The legacy branch cannot claim an Anthropic key's "sk-ant-" prefix.
  def self.key_pattern = /\Ask-(proj-|svcacct-|[A-Za-z0-9]{20})/

  DEFAULT_ROUTE = { model: "gpt-6-sol", effort: "none" }.freeze
  MODEL_FOR_PURPOSE = {
    "generate_exercise" => { model: "gpt-6.1-sol", effort: "high" },
    "judge_section"     => { model: "gpt-6-astra", effort: "low", reasoning_allowance: 25_000 }
  }.then { |routes| routes.merge("retry_section" => routes.fetch("generate_exercise")) }.freeze

  def self.judge_reasoning_allowance = MODEL_FOR_PURPOSE.fetch("judge_section").fetch(:reasoning_allowance)

  REASONING_OFF = {
    "gpt-6-sol"  => "none",
    "gpt-6-luna" => "none"
  }.freeze

  JSON_MODE_REQUEST = "Reply with a JSON object matching this JSON Schema:".freeze

  # An exhausted-quota 429 is retried like any other, since retry_statuses match on status alone.
  RETRY_OPTIONS = retry_options(retry_statuses: [ 429, 500, 502, 503, 504 ])

  private

  def provider_name = "OpenAI"

  # A call reasoning within an allowance can spend most of it before timing out, so its timeout is not retried.
  def long_running?(request) = super || route_for(request.purpose).key?(:reasoning_allowance)

  def request_body(request)
    route = route_for(request.purpose)
    body = {
      model:        route[:model],
      instructions: request.system,
      input:        request.history.map { |turn| { role: turn[:role], content: turn[:content] } } +
                    [ { role: "user", content: user_content(request) } ],
      store:        false
    }
    effort = effort_for(route, capped: request.max_tokens.present?)
    body[:reasoning] = { effort: effort } if effort
    body[:max_output_tokens] = request.max_tokens + route.fetch(:reasoning_allowance, 0) if request.max_tokens
    # JSON mode with the schema in the prompt, since strict schemas forbid VerdictSchema's root anyOf and optional fields.
    body[:text] = { format: { type: "json_object" } } if request.response_schema
    body
  end

  def user_content(request)
    return request.prompt unless request.response_schema

    "#{request.prompt}\n\n#{JSON_MODE_REQUEST}\n#{request.response_schema.to_json}"
  end

  INSUFFICIENT_QUOTA = "insufficient_quota".freeze
  RATE_LIMIT_FAMILIES = %w[requests tokens].freeze

  def raise_for_status(resp, sensitive: false)
    raise_if_key_rejected("OpenAI", resp.status)
    error = error_envelope(resp.body)
    raise_if_out_of_credit(error, resp.status, sensitive: sensitive)
    if explicit_model_route && resp.status == 404 && error["code"] == "model_not_found"
      raise ProviderError::ModelUnavailableError.new(http_status: 404)
    end

    if resp.status == 429
      raise ProviderError::RateLimitError.new("OpenAI API error 429", http_status: 429,
                                              quota_id: safe_quota_id(quota_id_from(resp, error), sensitive: sensitive), retry_after: retry_after_seconds(resp))
    end

    raise provider_http_error(resp, error, sensitive: sensitive)
  end

  def raise_if_out_of_credit(error, status, sensitive: false)
    return unless status == 402 || (status == 429 && error["code"] == INSUFFICIENT_QUOTA)

    code = ", #{error['code']}" unless sensitive
    Rails.logger.warn("OpenAI reports the account is out of credit (HTTP #{status}#{code})")
    raise ProviderError::BillingError.new("OpenAI reports the account is out of credit", http_status: status)
  end

  def quota_id_from(resp, error)
    family = RATE_LIMIT_FAMILIES.find { |name| resp.headers["x-ratelimit-remaining-#{name}"].to_s == "0" }
    family ? "x-ratelimit-#{family}" : error["code"].presence || "rate_limit_exceeded"
  end

  def routed_model(purpose) = route_for(purpose)[:model]

  def read_result(parsed, request)
    usage = read_usage(parsed, route_for(request.purpose))
    return unfinished_reply(usage, parsed["status"], sensitive: request.sensitive?) unless FINISHED_STATUSES.include?(parsed["status"])

    content = object_list(parsed, "output").select { |item| item["type"] == "message" }.flat_map { |item| object_list(item, "content") }
    usage.merge(
      text:      joined_text(content.select { |part| part["type"] == "output_text" }),
      truncated: parsed["status"] == "incomplete" && !filtered?(parsed),
      refusal:   refusal_category(parsed, content)
    )
  end

  def read_usage(parsed, route)
    counts = UsageCounts.new(self.class)
    usage = counts.object(parsed, "usage", required: true)
    details = counts.object(usage, "input_tokens_details")
    cached_tokens = counts.count(details, "cached_tokens")
    cache_write_tokens = counts.count(details, "cache_write_tokens")

    counts.mark(
      input_tokens:  counts.uncached(counts.count(usage, "input_tokens", required: true), cached_tokens, cache_write_tokens, field: "input_tokens"),
      output_tokens: counts.count(usage, "output_tokens", required: true),
      model:         route[:model],
      cache_read_tokens:  cached_tokens,
      cache_write_tokens: cache_write_tokens
    )
  end

  def route_for(purpose)
    explicit_model_route || MODEL_FOR_PURPOSE.fetch(purpose, DEFAULT_ROUTE)
  end

  def effort_for(route, capped:)
    return route[:effort] if explicit_model_route

    if capped && !route.key?(:reasoning_allowance)
      reasoning_off_for(route[:model])
    else
      route[:effort]
    end
  end

  def reasoning_off_for(model)
    REASONING_OFF.fetch(model) { raise ProviderError::UnsupportedRouteError, "#{model} cannot turn reasoning off, so it cannot take a capped call" }
  end

  # A content filter also reports "incomplete", so it is told apart from truncation here.
  def filtered?(parsed)
    object_field(parsed, "incomplete_details")["reason"] == "content_filter"
  end

  def refusal_category(parsed, content)
    return "content_filter" if filtered?(parsed)

    "unspecified" if content.any? { |part| part["type"] == "refusal" }
  end

  def auth_headers = { "authorization" => "Bearer #{@api_key}" }

  def build_connection = provider_connection(RETRY_OPTIONS, auth_headers)
end
