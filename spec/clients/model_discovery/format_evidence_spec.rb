require "rails_helper"

RSpec.describe ModelDiscovery::FormatEvidence do
  let(:openai_url) { "https://developers.openai.com/api/docs/guides/structured-outputs.md" }
  let(:gemini_url) { "https://aistudio.google.com/docs/structured-output.md" }

  def code(language, body)
    fence = 96.chr * 3
    "#{fence}#{language}\n#{body}#{fence}\n"
  end

  def gemini_example(model, endpoint: GeminiService::API_URL, revision: "2026-05-20", type: "text", schema: { "type" => "object" })
    payload = { model: model, input: "Écrire une réponse JSON.", response_format: { type: type, mime_type: "application/json", schema: schema } }
    code("shell", <<~SHELL)
      curl -X POST "#{endpoint}" -H "Api-Revision: #{revision}" -d '#{payload.to_json}'
    SHELL
  end

  it "recognizes an exact OpenAI Responses JSON object example for its own model only" do
    examples = code("typescript", <<~TYPESCRIPT)
      const first = await openai.responses.create({
        model: "response-example",
        text: { format: { type: "json_object" } },
      });
      const second = await openai.chat.completions.create({
        model: "chat-example",
        response_format: { type: "json_object" },
      });
      const third = await openai.responses.create({
        model: "schema-example",
        text: { format: { type: "json_schema" } },
      });
      const fourth = await openai.responses.create({
        model: "nested-example",
        extra: {
          text: { format: { type: "json_object" } },
        }
      });
    TYPESCRIPT
    document = [ "## JSON mode", examples, "## Other", examples.gsub("response-example", "outside-section") ].join("\n")
    expect(ModelDiscovery::PublicSource).to receive(:read).with(hash_including(url: openai_url)).and_yield(document.b)

    expect(described_class.entries("openai")).to eq("response-example" => "responses_json_object")
  end

  it "recognizes an exact Gemini native schema example with the supported endpoint and revision" do
    document = gemini_example("gemini-example").lines.map { |line| "  #{line}" }.join +
      gemini_example("legacy-shape", revision: "2026-05-07").sub("Api-Revision", "api-revision") +
      gemini_example("other-endpoint", endpoint: "https://generativelanguage.googleapis.com/v1beta/models/example:generateContent") +
      gemini_example("wrong-shape", type: "image") +
      gemini_example("unspecified-schema", schema: {})

    expect(ModelDiscovery::PublicSource).to receive(:read).with(hash_including(url: gemini_url)).and_yield(document.b)
    expect(described_class.entries("gemini")).to eq("gemini-example" => "interactions_json_schema")
  end

  it "retains no newly discovered formats from malformed official examples" do
    doc = code("shell", <<~SHELL)
      curl -X POST "#{GeminiService::API_URL}" -H "Api-Revision: 2026-05-20" -d '{"model": broken}'
    SHELL
    expect(ModelDiscovery::PublicSource).to receive(:read).with(hash_including(url: gemini_url)).and_yield(doc)
    expect(described_class.entries("gemini")).to be_nil
  end

  it "uses native capability evidence for Anthropic without a public request" do
    expect(ModelDiscovery::PublicSource).not_to receive(:read)
    expect(described_class.entries("anthropic")).to be_nil
  end
end
