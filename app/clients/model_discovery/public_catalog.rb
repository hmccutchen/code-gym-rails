class ModelDiscovery::PublicCatalog
  extend ModelDiscovery::Projection

  URL = "https://rubyllm.com/models.json"
  CACHE_KEY = "model-discovery/rubyllm/v1"
  MAX_BYTES = 8.megabytes
  MAX_ROWS = 10_000
  MAX_REASONING_OPTIONS = 16
  STANDARD_PRICE_KEYS = %w[input_per_million output_per_million cache_read_input_per_million cache_write_input_per_million].freeze

  def self.entries
    ModelDiscovery::PublicSource.read(cache_key: CACHE_KEY, url: URL, byte_limit: MAX_BYTES) do |body|
      project(ModelDiscovery::Transport.json(body))
    end
  end

  def self.project(rows)
    return unless rows.is_a?(Array) && rows.size <= MAX_ROWS && rows.all?(Hash)

    providers = ModelDiscovery.providers.index_with { {} }
    rows.each do |row|
      models = providers[row["provider"]]
      next unless models

      id = ProviderRoute.reported_model(row["id"], key: nil)
      return if id.nil? || models.key?(id)

      models[id] = model(row)
    end
    providers.reject { |_provider, models| models.empty? }
  end

  def self.model(row)
    metadata = row["metadata"].is_a?(Hash) ? row["metadata"] : {}
    modalities = row["modalities"].is_a?(Hash) ? row["modalities"] : {}
    { "name" => display_name(row["name"]), "input_modalities" => string_list(modalities["input"]),
      "output_modalities" => string_list(modalities["output"]), "capabilities" => string_list(row["capabilities"]),
      "context_window" => positive_integer(row["context_window"]), "max_output_tokens" => positive_integer(row["max_output_tokens"]),
      "reasoning" => boolean(metadata["reasoning"]), "reasoning_options" => reasoning_options(metadata["reasoning_options"]),
      "supported_generation_methods" => string_list(metadata["supported_generation_methods"]),
      "pricing" => pricing(row["pricing"]), "deprecated" => metadata["status"] == "deprecated" ? true : nil,
      "source" => "rubyllm", "source_updated_at" => iso_date(metadata["last_updated"])
    }.compact
  end

  def self.reasoning_options(value)
    return unless value.is_a?(Array) && value.size <= MAX_REASONING_OPTIONS

    value.filter_map do |item|
      next unless item.is_a?(Hash) && (type = string_list([ item["type"] ])&.first)

      { "type" => type, "values" => string_list(item["values"]),
        "min" => positive_integer(item["min"]), "max" => positive_integer(item["max"]) }.compact
    end
  end

  def self.pricing(value)
    return unless value.is_a?(Hash) && value["text_tokens"].is_a?(Hash)

    standard = value["text_tokens"]["standard"]
    return unless standard.is_a?(Hash)

    standard.slice(*STANDARD_PRICE_KEYS).select { |_key, rate| rate.is_a?(Numeric) && rate.between?(0, 10_000) }.presence
  end
  private_class_method :project, :model, :reasoning_options, :pricing
end
