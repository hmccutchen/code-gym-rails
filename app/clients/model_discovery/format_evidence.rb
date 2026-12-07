require "shellwords"

module ModelDiscovery::FormatEvidence
  MAX_DOCUMENT_BYTES = 256.kilobytes
  GEMINI_STEPS_REVISION = "2026-05-20".freeze
  ID = /[A-Za-z0-9][A-Za-z0-9._-]{0,254}/
  SOURCES = {
    "openai" => [ "https://developers.openai.com/api/docs/guides/structured-outputs.md", ->(body) { openai_models(body) } ].freeze,
    "gemini" => [ "https://aistudio.google.com/docs/structured-output.md", ->(body) { gemini_models(body) } ].freeze
  }.freeze

  def self.entries(provider)
    source = SOURCES[provider]
    return unless source

    url, parser = source
    ModelDiscovery::PublicSource.read(cache_key: "model-discovery/official-formats/#{provider}/v1", url: url, byte_limit: MAX_DOCUMENT_BYTES) do |body|
      parser.call(ModelDiscovery::Transport.utf8(body))
    end
  end

  def self.openai_models(body)
    section = body.lines.drop_while { |line| line.strip != "## JSON mode" }.drop(1).take_while { |line| !line.start_with?("## ") }
    models = examples(section.join, "typescript").flat_map do |example|
      example.scan(/\.responses\.create\(\{[ \t]*\r?\n(.*?)^[ \t]*\}\);?[ \t]*\r?$/m).flatten.filter_map do |parameters|
        openai_model(parameters)
      end
    end
    models.index_with { ModelCompatibility::Openai::JUDGE_FORMAT }.presence
  end

  def self.openai_model(parameters)
    model = parameters.lines.first&.match(/\A(?<indent>[ \t]+)model: ["'](?<id>#{ID})["'],[ \t]*\r?\n?\z/)
    return unless model
    return unless parameters.lines.count { |line| line.start_with?("#{model[:indent]}model:") } == 1

    format = /\A#{Regexp.escape(model[:indent])}text: \{ format: \{ type: ["']json_object["'] \} \},?[ \t]*\r?\n?\z/
    model[:id] if parameters.lines.any? { |line| line.match?(format) }
  end

  def self.gemini_models(body)
    models = examples(body, "shell|bash|sh").filter_map { |example| gemini_model(example) }
    models.index_with { ModelCompatibility::Gemini::JUDGE_FORMAT }.presence
  end

  def self.gemini_model(example)
    args = Shellwords.split(example.gsub(/\\\r?\n/, " "))
    return unless args.first(4) == [ "curl", "-X", "POST", GeminiService::API_URL ]

    revisions = args.each_cons(2).filter_map { |option, value| value[/\Aapi-revision:[ \t]*(.*)\z/i, 1]&.strip if option == "-H" }
    return unless (revisions - [ GEMINI_STEPS_REVISION ]).empty?

    bodies = args.each_cons(2).filter_map { |option, value| value if option == "-d" }
    return unless bodies.one?

    request = JSON.parse(bodies.first)
    return unless request.is_a?(Hash) && request["model"].is_a?(String) && request["model"].match?(/\A#{ID}\z/)

    format = request["response_format"]
    return unless format.is_a?(Hash) && format["type"] == "text" && format["mime_type"] == "application/json" &&
      format["schema"].is_a?(Hash) && format["schema"].present?

    request.fetch("model")
  rescue ArgumentError, JSON::ParserError
    nil
  end

  def self.examples(body, languages)
    body.scan(/^([ \t]*)\x60{3}(?:#{languages})[ \t]*\r?\n(.*?)^\1\x60{3}[ \t]*\r?$/m).map(&:last)
  end
  private_class_method :openai_models, :openai_model, :gemini_models, :gemini_model, :examples
end
