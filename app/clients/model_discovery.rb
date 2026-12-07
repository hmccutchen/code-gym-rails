class ModelDiscovery
  TOTAL_SECONDS = 12
  MAX_PAGES = 12
  MAX_ROWS = 2048
  MAX_BYTES = 4.megabytes

  class Error < StandardError
    attr_reader :category

    def initialize(category)
      @category = category
      super("Model discovery failed (#{category})")
    end
  end

  def self.providers = native_adapters.keys

  def self.list(provider:, api_key:, &credential_check)
    adapter = native_adapters[provider]
    raise Error, "authentication" unless adapter && api_key.is_a?(String) && AiProvider::KEY_SHAPE.match?(api_key)

    Transport.within(seconds: TOTAL_SECONDS) { collect(adapter, api_key, credential_check) }
  end

  def self.native_adapters
    [ Native::Anthropic, Native::Gemini, Native::Openai ].index_by(&:provider_key)
  end
  private_class_method :native_adapters

  def self.collect(adapter, key, credential_check)
    rows = {}
    cursors = Set.new
    cursor = nil
    remaining = MAX_BYTES

    MAX_PAGES.times do
      credential_check&.call
      response = Transport.get(adapter.endpoint, params: adapter.params(cursor), headers: adapter.headers(key), byte_limit: remaining)
      remaining -= response.body.bytesize
      page, cursor = adapter.page(response, key: key)
      page.each { |row| append_row!(rows, row) }

      return rows.values if cursor.nil?

      raise Error, "invalid_response" if page.empty? || remaining.zero? || !cursors.add?(cursor)
    end
    raise Error, "invalid_response"
  end
  private_class_method :collect

  def self.append_row!(rows, row)
    id = row.fetch("id")
    raise Error, "invalid_response" if rows.key?(id) || rows.size >= MAX_ROWS

    rows[id] = row
  end
  private_class_method :append_row!
end
