module ModelDiscovery::EndpointEvidence
  MAX_DOCUMENT_BYTES = 128.kilobytes
  MAX_ROWS = 200
  TABLE_DIVIDER = /\A\|[\s|:-]+\|\z/
  ID = /[A-Za-z0-9][A-Za-z0-9._-]{0,254}/
  OPENAI_HEADER = "| Model | Context window | Max output | Supported endpoints |"
  GEMINI_HEADING = "## Supported models & agents"
  GEMINI_HEADER = "| Model Name | Type | Model ID |"
  SOURCES = {
    "openai" => [ "https://developers.openai.com/api/docs/models/compare.md", ->(body) { openai_rows(body) } ].freeze,
    "gemini" => [ "https://aistudio.google.com/docs/interactions-overview.md", ->(body) { gemini_rows(body) } ].freeze
  }.freeze

  def self.entries(provider)
    source = SOURCES[provider]
    return unless source

    url, parser = source
    ModelDiscovery::PublicSource.read(cache_key: "model-discovery/official-endpoints/#{provider}/v1", url: url, byte_limit: MAX_DOCUMENT_BYTES) do |body|
      source = body.dup.force_encoding(Encoding::UTF_8)
      parser.call(source) if source.valid_encoding?
    end
  end

  def self.openai_rows(body)
    table(body.lines.map(&:strip), OPENAI_HEADER) do |cells|
      return unless cells.size == 4 && cells.last.present?

      model = cells.first.match(%r{\A\[[^\]]+\]\(/api/docs/models/(#{ID})\.md\)(?: · .*)?\z})
      return unless model

      [ model[1], cells.last.split(",").map(&:strip).include?("Responses") ]
    end
  end

  def self.gemini_rows(body)
    section = body.lines.map(&:strip).drop_while { |line| !line.start_with?(GEMINI_HEADING) }
    table(section.drop(1).take_while { |line| !line.start_with?("## ") }, GEMINI_HEADER) do |cells|
      return unless cells.size == 3 && %w[Model Agent].include?(cells[1])

      model = cells.last.match(/\A`(#{ID})`\z/)
      return unless model

      [ model[1], cells[1] == "Model" ]
    end&.select { |_id, supported| supported }.presence
  end

  def self.table(lines, header)
    index = lines.index(header)
    return unless index && lines[index + 1]&.match?(TABLE_DIVIDER)

    table_rows = lines.drop(index + 2).take_while { |line| line.start_with?("|") }
    return if table_rows.empty? || table_rows.size > MAX_ROWS
    return unless table_rows.all? { |line| line.end_with?("|") }

    rows = table_rows.map { |line| yield line.delete_prefix("|").delete_suffix("|").split("|", -1).map(&:strip) }
    rows.to_h if rows.pluck(0).uniq.size == rows.size
  end
  private_class_method :openai_rows, :gemini_rows, :table
end
