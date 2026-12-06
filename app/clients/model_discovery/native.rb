class ModelDiscovery::Native
  extend ModelDiscovery::Projection

  def self.page(response, key:)
    response.check_status!
    body = response.json
    raise ModelDiscovery::Error, "invalid_response" unless body.is_a?(Hash)

    extract_page(body, key: key)
  end

  def self.model_id(value, key:)
    ProviderRoute.reported_model(value, key: key) || raise(ModelDiscovery::Error, "invalid_response")
  end

  def self.project_rows(rows)
    raise ModelDiscovery::Error, "invalid_response" unless rows.is_a?(Array)

    rows.map do |row|
      raise ModelDiscovery::Error, "invalid_response" unless row.is_a?(Hash)

      yield(row)
    end
  end

  def self.datetime(value)
    return unless value.is_a?(String) && value.bytesize <= 64

    Time.iso8601(value).utc.iso8601
  rescue ArgumentError
    nil
  end

  private_class_method :model_id, :project_rows, :datetime
end
