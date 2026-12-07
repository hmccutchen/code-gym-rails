class AiProvider
  def self.all
    [ ClaudeService, GeminiService, OpenaiService, FakeService ]
  end

  def self.keys
    all.map(&:provider_key)
  end

  def self.find(key)
    all.find { |provider| provider.provider_key == key }
  end

  # Unknown or invalid keys fall back to the "unknown" label, so the UI never shows "translation missing".
  def self.label(key)
    I18n.t("providers.#{key.presence || 'unknown'}", default: :"providers.unknown")
  end

  def self.daily_quota_reset_at(key, failed_at) = (find(key.to_s) || AiService).daily_quota_reset_at(failed_at)

  MODEL_ID = %r{\A[a-zA-Z0-9][a-zA-Z0-9_:./-]{0,254}\z}

  def self.model_id?(value)
    value.is_a?(String) && value.bytesize <= 255 && MODEL_ID.match?(value) && !detect(value)
  end

  MAX_KEY_LENGTH = 512

  # A key travels in an HTTP header, so anything but one run of printable ASCII is refused before a provider sees it.
  KEY_SHAPE = /\A[\x21-\x7E]{1,#{MAX_KEY_LENGTH}}\z/

  def self.detect(api_key)
    return unless KEY_SHAPE.match?(api_key.to_s)

    all.find { |provider| provider.key_pattern&.match?(api_key) }&.provider_key
  end
end
