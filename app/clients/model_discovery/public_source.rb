class ModelDiscovery::PublicSource
  FRESH_FOR = 12.hours
  RETRY_AFTER = 15.minutes
  RETAIN_FOR = 36.hours
  TOTAL_SECONDS = 8
  SAFE_ETAG = /\A(?:W\/)?"[\x21\x23-\x7e]{1,128}"\z/

  def self.read(cache_key:, url:, byte_limit:)
    cache = Rails.cache
    snapshot = cache.read(cache_key)
    return snapshot.fetch("entries") if snapshot && snapshot.fetch("fetched_at") > FRESH_FOR.ago
    return snapshot&.fetch("entries") unless cache.write("#{cache_key}/attempt", true, expires_in: RETRY_AFTER, unless_exist: true)

    refreshed = refresh(url, byte_limit, snapshot) { |response| yield response.body }
    cache.write(cache_key, refreshed, expires_in: RETAIN_FOR)
    refreshed.fetch("entries")
  rescue ModelDiscovery::Error
    snapshot&.fetch("entries")
  end

  def self.refresh(url, byte_limit, snapshot)
    headers = {}
    headers["If-None-Match"] = snapshot["etag"] if snapshot&.fetch("etag", nil)
    response = ModelDiscovery::Transport.within(seconds: TOTAL_SECONDS) do
      ModelDiscovery::Transport.get(url, headers: headers, byte_limit: byte_limit)
    end
    return snapshot.merge("fetched_at" => Time.current) if response.status == 304 && headers.key?("If-None-Match")

    response.check_status!
    entries = yield response
    raise ModelDiscovery::Error, "invalid_response" if entries.nil?

    { "entries" => entries, "etag" => response.etag&.match?(SAFE_ETAG) ? response.etag : nil, "fetched_at" => Time.current }
  end
  private_class_method :refresh
end
