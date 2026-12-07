class ModelDiscovery::Native::Openai < ModelDiscovery::Native
  def self.provider_key = OpenaiService.provider_key
  def self.endpoint = OpenaiService::MODELS_URL
  def self.params(_cursor) = {}
  def self.headers(key) = { "Authorization" => "Bearer #{key}" }

  def self.extract_page(body, key:)
    raise ModelDiscovery::Error, "invalid_response" unless body["object"] == "list" && !body["has_more"]

    rows = project_rows(body["data"]) do |row|
      raise ModelDiscovery::Error, "invalid_response" unless row["object"] == "model"

      { "id" => model_id(row["id"], key: key), "shutdown_at" => iso_date(row["shutdown_date"]) }.compact
    end
    [ rows, nil ]
  end

  private_class_method :extract_page
end
