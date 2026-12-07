require "rails_helper"

RSpec.describe ModelDiscovery::PublicCatalog do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) { Faraday.new { |f| f.adapter :test, stubs } }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:public_row) do
    { id: "model-one", provider: "openai", name: "First Model", context_window: 100_000, max_output_tokens: 32_000,
      modalities: { input: [ "text", "image" ], output: [ "text" ] }, capabilities: %w[structured_output reasoning],
      pricing: { text_tokens: { standard: { input_per_million: 1.25, output_per_million: 6 }, long_context: { input_per_million: 2 } } },
      metadata: { reasoning_options: [ { type: "effort", values: %w[none low high] } ], status: "deprecated", reasoning: true, last_updated: "2026-11-20", secret: "discard" } }
  end

  before do
    allow(ModelDiscovery::Transport).to receive(:connection).and_return(connection)
    allow(Rails).to receive(:cache).and_return(cache)
  end

  after { stubs.verify_stubbed_calls }

  it "validates the projected public fields, keeps namespaces distinct and reads cached entries" do
    url = "/models.json"
    stubs.get(url) do |request|
      expect(request.url.host).to eq("rubyllm.com")
      expect(request.request_headers).not_to include("Authorization", "x-api-key", "x-goog-api-key")
      expect(request.params).to be_empty
      [ 200, { "ETag" => '"version-one"' }, [ public_row, public_row.merge(provider: "azure") ].to_json ]
    end

    expected = { "openai" => { "model-one" => {
      "name" => "First Model", "input_modalities" => %w[text image], "output_modalities" => [ "text" ],
      "capabilities" => %w[structured_output reasoning], "context_window" => 100_000, "max_output_tokens" => 32_000,
      "reasoning_options" => [ { "type" => "effort", "values" => %w[none low high] } ],
      "pricing" => { "input_per_million" => 1.25, "output_per_million" => 6 },
      "deprecated" => true, "reasoning" => true, "source" => "rubyllm", "source_updated_at" => "2026-11-20"
    } } }
    expect(described_class.entries).to eq(expected)
    expect(described_class.entries).to eq(expected)
  end

  it "refreshes conditionally and retains the last good projection after a later failure" do
    stubs.get("/models.json") { [ 200, { "ETag" => '"version-one"' }, [ public_row ].to_json ] }
    expected = described_class.entries

    travel 13.hours
    stubs.get("/models.json") do |request|
      expect(request.request_headers["If-None-Match"]).to eq('"version-one"')
      [ 304, {}, "" ]
    end
    expect(described_class.entries).to eq(expected)

    travel 13.hours
    stubs.get("/models.json") { [ 503, {}, "source unavailable" ] }
    expect(described_class.entries).to eq(expected)
    expect(described_class.entries).to eq(expected)
  end

  it "returns nil when the first shared feed attempt is unavailable" do
    stubs.get("/models.json") { [ 200, {}, '{"unexpected": "envelope"}' ] }

    expect(described_class.entries).to be_nil
    expect(described_class.entries).to be_nil
  end
end
