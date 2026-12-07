class ModelDiscovery::Transport
  class TimeBudgetExceeded < StandardError
  end
  private_constant :TimeBudgetExceeded

  Response = Data.define(:status, :body, :etag) do
    def json = ModelDiscovery::Transport.json(body)

    def check_status!
      case status
      when 200 then nil
      when 401 then raise ModelDiscovery::Error, "authentication"
      when 403 then raise ModelDiscovery::Error, "forbidden"
      when 429 then raise ModelDiscovery::Error, "rate_limited"
      when 408, 500..599 then raise ModelDiscovery::Error, "temporary"
      else raise ModelDiscovery::Error, "invalid_response"
      end
    end
  end

  def self.utf8(body)
    source = body.dup.force_encoding(Encoding::UTF_8)
    raise ModelDiscovery::Error, "invalid_response" unless source.valid_encoding?

    source
  end

  def self.json(body)
    JSON.parse(utf8(body))
  rescue JSON::ParserError
    raise ModelDiscovery::Error, "invalid_response", cause: nil
  end

  def self.within(seconds:, &block)
    Timeout.timeout(seconds, TimeBudgetExceeded, &block)
  rescue TimeBudgetExceeded
    raise ModelDiscovery::Error, "temporary", cause: nil
  end

  def self.get(url, params: {}, headers: {}, byte_limit:)
    body = +"".b
    streamed = false
    response = connection.get(url, params, headers) do |request|
      request.options.on_data = ->(chunk, size, _env) do
        raise ModelDiscovery::Error, "invalid_response" if size > byte_limit

        streamed = true
        body << chunk.b
      end
    end
    body = response.body unless streamed
    raise ModelDiscovery::Error, "invalid_response" unless body.is_a?(String) && body.bytesize <= byte_limit

    Response.new(status: response.status, body: body, etag: response.headers["etag"])
  rescue Faraday::Error
    raise ModelDiscovery::Error, "temporary", cause: nil
  end

  def self.connection
    Faraday.new do |connection|
      connection.options.open_timeout = CallProfiles::KEY_CHECK_OPEN_TIMEOUT
      connection.options.timeout = CallProfiles::KEY_CHECK_READ_TIMEOUT
      connection.headers["Accept-Encoding"] = "identity"
      connection.adapter :net_http
    end
  end
  private_class_method :connection
end
