class ModelDiscovery::Native::Gemini < ModelDiscovery::Native
  def self.provider_key = GeminiService.provider_key
  def self.endpoint = GeminiService::MODELS_URL
  def self.headers(key) = { "x-goog-api-key" => key }
  def self.params(cursor) = { "pageSize" => 100, "pageToken" => cursor }.compact

  def self.page(response, key:)
    if response.status == 400
      body = response.json
      if body.is_a?(Hash) && GeminiService.invalid_key_error?(body["error"])
        raise ModelDiscovery::Error, "authentication"
      end
    end
    super
  end

  def self.extract_page(body, key:)
    rows = project_rows(body["models"]) { |row| project(row, key: key) }
    [ rows, next_cursor(body["nextPageToken"], key: key) ]
  end

  def self.project(row, key:)
    resource = row["name"]
    raise ModelDiscovery::Error, "invalid_response" unless resource.is_a?(String) && resource.start_with?("models/")

    { "id" => model_id(resource.delete_prefix("models/"), key: key), "name" => display_name(row["displayName"], key: key),
      "max_input_tokens" => positive_integer(row["inputTokenLimit"]), "max_output_tokens" => positive_integer(row["outputTokenLimit"]),
      "supported_generation_methods" => string_list(row["supportedGenerationMethods"], key: key), "thinking" => boolean(row["thinking"])
    }.compact
  end

  def self.next_cursor(value, key:)
    return if value.nil? || value == ""

    unless value.is_a?(String) && value.match?(%r{\A[a-zA-Z0-9_+=./:-]{1,1024}\z}) && !value.include?(key)
      raise ModelDiscovery::Error, "invalid_response"
    end

    value
  end
  private_class_method :extract_page, :project, :next_cursor
end
