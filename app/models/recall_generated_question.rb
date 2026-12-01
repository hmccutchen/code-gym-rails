class RecallGeneratedQuestion
  VERSION = 1
  SCHEMA_VERSION = 1
  UUID_FORMAT = /\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/i
  PURPOSES = %w[reinforcement retention].freeze
  CHOICE_IDS = %w[a b c d].freeze
  STEM_LIMIT = 480
  CHOICE_LIMIT = 240
  EXPLANATION_LIMIT = 480
  FIELDS = %w[concept bucket purpose stem choices correct_choice_id explanation].freeze

  Question = Data.define(:id, :version, *FIELDS.map(&:to_sym)) do
    include RecallQuestion
  end

  def self.load(id:, version:, payload:)
    return unless valid_identity?(id: id, version: version) && valid_payload?(payload)

    fields = payload.except("schema_version").deep_dup
    deep_freeze(fields)
    Question.new(id: id.dup.freeze, version: version, **fields.symbolize_keys)
  end

  def self.valid_identity?(id:, version:)
    version.eql?(VERSION) && id.is_a?(String) && id.ascii_only? && UUID_FORMAT.match?(id)
  end

  def self.valid_payload?(payload)
    return false unless payload.is_a?(Hash) && payload.size == FIELDS.size + 1 && FIELDS.all? { |field| payload.key?(field) }

    payload["schema_version"].eql?(SCHEMA_VERSION) &&
      ConceptBucket.valid_identity?(concept: payload["concept"], bucket: payload["bucket"]) &&
      PURPOSES.include?(payload["purpose"]) &&
      valid_text?(payload["stem"], STEM_LIMIT) &&
      valid_text?(payload["explanation"], EXPLANATION_LIMIT) &&
      valid_choices?(payload["choices"], payload["correct_choice_id"])
  end

  def self.valid_choices?(choices, correct_id)
    return false unless choices.is_a?(Array) && (3..CHOICE_IDS.size).cover?(choices.size)
    return false unless choices.all? { |choice| valid_choice?(choice) }

    ids = choices.pluck("id")
    ids.sort == CHOICE_IDS.first(choices.size) && ids.include?(correct_id) &&
      choices.pluck("text").map { |text| text.squish.downcase }.uniq.size == choices.size
  end

  def self.valid_choice?(choice)
    choice.is_a?(Hash) && choice.size == 2 && CHOICE_IDS.include?(choice["id"]) && valid_text?(choice["text"], CHOICE_LIMIT)
  end

  def self.valid_text?(value, limit)
    value.is_a?(String) && value.valid_encoding? && value.bytesize <= limit && value.present? && !value.include?("\0")
  end

  def self.deep_freeze(value)
    case value
    when Hash then value.each { |key, item| deep_freeze(key); deep_freeze(item) }
    when Array then value.each { |item| deep_freeze(item) }
    end
    value.freeze
  end

  private_class_method :valid_payload?, :valid_choices?, :valid_choice?, :valid_text?, :deep_freeze
end
