class ModelDiscovery::Native::Anthropic < ModelDiscovery::Native
  LIFECYCLE_STAGES = %w[active deprecated retired].freeze
  THINKING_MODES = %w[disabled enabled adaptive between_tools].freeze
  EFFORT_LEVELS = %w[low medium high xhigh max].freeze

  def self.provider_key = ClaudeService.provider_key
  def self.endpoint = ClaudeService::MODELS_URL
  def self.headers(key) = { "x-api-key" => key, "anthropic-version" => "2026-10-21" }
  def self.params(cursor) = { "lifecycle" => LIFECYCLE_STAGES, "limit" => 100, "after_id" => cursor }.compact

  def self.extract_page(body, key:)
    more = boolean(body["has_more"])
    raise ModelDiscovery::Error, "invalid_response" if more.nil?

    rows = project_rows(body["data"]) { |row| project(row, key: key) }
    cursor = model_id(body["last_id"], key: key) if more
    raise ModelDiscovery::Error, "invalid_response" if more && cursor != rows.last&.fetch("id")

    [ rows, cursor ]
  end

  def self.project(row, key:)
    raise ModelDiscovery::Error, "invalid_response" unless row["type"] == "model"

    { "id" => model_id(row["id"], key: key), "name" => display_name(row["display_name"], key: key),
      "lifecycle" => LIFECYCLE_STAGES.find { |stage| stage == row["lifecycle"] },
      "deprecated_at" => datetime(row["deprecated_at"]), "shutdown_at" => datetime(row["retires_at"]),
      "max_input_tokens" => positive_integer(row["max_input_tokens"]), "max_output_tokens" => positive_integer(row["max_tokens"])
    }.compact.merge(capabilities(row["capabilities"]))
  end

  def self.capabilities(value)
    return {} unless value.is_a?(Hash)

    thinking = supported_modes(value["thinking"])
    effort = value["effort"]
    levels = EFFORT_LEVELS.select { |level| supported?(effort[level]) == true } if supported?(effort) == true
    { "structured_outputs" => supported?(value["structured_outputs"]),
      "thinking_modes" => thinking, "effort_levels" => levels }.compact
  end

  def self.supported_modes(thinking)
    return unless thinking.is_a?(Hash) && thinking["types"].is_a?(Hash)

    THINKING_MODES.index_with { |mode| supported?(thinking["types"][mode]) }.compact
  end

  def self.supported?(value)
    boolean(value["supported"]) if value.is_a?(Hash)
  end
  private_class_method :extract_page, :project, :capabilities, :supported_modes, :supported?
end
