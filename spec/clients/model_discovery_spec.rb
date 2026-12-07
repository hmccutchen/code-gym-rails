require "rails_helper"

RSpec.describe ModelDiscovery do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) { Faraday.new { |f| f.adapter :test, stubs } }
  let(:openai_key) { "sk-proj-native-list-test" }

  before { allow(ModelDiscovery::Transport).to receive(:connection).and_return(connection) }
  after { stubs.verify_stubbed_calls }

  it "lists OpenAI with a bearer header and retains an exact ID and shutdown date" do
    stubs.get("/v1/models") do |request|
      expect(request.url.host).to eq("api.openai.com")
      expect(request.request_headers["Authorization"]).to eq("Bearer #{openai_key}")
      expect(request.params).to be_empty
      [ 200, {}, { object: "list", data: [
        { id: "ft:gpt-example:user:2026", object: "model", shutdown_date: "2026-12-20", owned_by: "private-organization" }
      ] }.to_json ]
    end

    expect(described_class.list(provider: "openai", api_key: openai_key)).to eq([
      { "id" => "ft:gpt-example:user:2026", "shutdown_at" => "2026-12-20" }
    ])
  end

  it "uses Anthropic's discovery version and follows the cursor through the retired catalog" do
    stubs.get("/v1/models") do |request|
      expect(request.url.host).to eq("api.anthropic.com")
      expect(request.request_headers).to include("x-api-key" => "sk-ant-native-list-test", "anthropic-version" => "2026-10-21")
      expect(request.params).to include("lifecycle" => %w[active deprecated retired])
      expect(request.params["after_id"]).to be_nil
      types = { disabled: { supported: true }, enabled: { supported: false } }
      row = { id: "claude-example", type: "model", display_name: "Claude Example", lifecycle: "deprecated",
        deprecated_at: "2026-11-20T00:00:00Z", retires_at: "2026-12-01T00:00:00Z", max_input_tokens: 128_000, max_tokens: 8192,
        capabilities: { structured_outputs: { supported: true }, thinking: { supported: true, types: types },
          effort: { supported: true, low: { supported: true }, max: { supported: false } } } }
      [ 200, {}, { data: [ row ], has_more: true, last_id: "claude-example" }.to_json ]
    end
    stubs.get("/v1/models", { "x-api-key" => "sk-ant-native-list-test" }) do |request|
      expect(request.params["after_id"]).to eq("claude-example")
      [ 200, {}, { data: [ { id: "claude-retired", type: "model", lifecycle: "retired" } ], has_more: false }.to_json ]
    end

    checks = 0
    result = described_class.list(provider: "anthropic", api_key: "sk-ant-native-list-test") { checks += 1 }

    expect(checks).to eq(2)
    expect(result).to eq([ { "id" => "claude-example", "name" => "Claude Example", "lifecycle" => "deprecated",
      "deprecated_at" => "2026-11-20T00:00:00Z", "shutdown_at" => "2026-12-01T00:00:00Z",
      "max_input_tokens" => 128_000, "max_output_tokens" => 8192, "structured_outputs" => true,
      "thinking_modes" => { "disabled" => true, "enabled" => false }, "effort_levels" => [ "low" ] },
      { "id" => "claude-retired", "lifecycle" => "retired" } ])
  end

  it "pages Gemini with an opaque query token and strips only the resource prefix" do
    stubs.get("/v1beta/models") do |request|
      expect(request.url.host).to eq("generativelanguage.googleapis.com")
      expect(request.request_headers["x-goog-api-key"]).to eq("gemini-list-test")
      expect(request.params["pageToken"]).to be_nil
      row = { name: "models/model-one", displayName: "Model One", inputTokenLimit: 30_000,
        outputTokenLimit: 4096, supportedGenerationMethods: [ "generateContent" ], thinking: false }
      [ 200, {}, { models: [ row ], nextPageToken: "cursor+/:=" }.to_json ]
    end
    stubs.get("/v1beta/models") do |request|
      expect(request.params["pageToken"]).to eq("cursor+/:=")
      [ 200, {}, { models: [ { name: "models/model-two" } ] }.to_json ]
    end

    expect(described_class.list(provider: "gemini", api_key: "gemini-list-test")).to eq([
      { "id" => "model-one", "name" => "Model One", "max_input_tokens" => 30_000, "max_output_tokens" => 4096,
        "supported_generation_methods" => [ "generateContent" ], "thinking" => false },
      { "id" => "model-two" }
    ])
  end

  it "does not send a later page after the credential changes" do
    stubs.get("/v1beta/models") { [ 200, {}, { models: [ { name: "models/first" } ], nextPageToken: "next" }.to_json ] }
    check = double
    allow(check).to receive(:call).and_return(true, false)

    expect do
      described_class.list(provider: "gemini", api_key: "gemini-list-test") do
        raise "credential changed" unless check.call
      end
    end.to raise_error(RuntimeError, "credential changed")
  end

  it "rejects a repeated cursor, duplicate rows and partial pages" do
    {
      repeated_cursor: [ { models: [ { name: "models/second" } ], nextPageToken: "next" }, 200 ],
      duplicate_model: [ { models: [ { name: "models/first" } ] }, 200 ],
      bad_page: [ { error: "bad response" }, 200 ],
      missing_rows: [ { models: [], nextPageToken: "third" }, 200 ],
      upstream_error: [ { error: "bad response" }, 503 ]
    }.each do |name, (body, status)|
      first = { models: [ { name: "models/first" } ], nextPageToken: "next" }
      stubs.get("/v1beta/models") { [ 200, {}, first.to_json ] }
      stubs.get("/v1beta/models") { [ status, {}, body.to_json ] }

      expect do
        described_class.list(provider: "gemini", api_key: "gemini-list-test")
      end.to raise_error(ModelDiscovery::Error) { |error|
        expect(error.category).to eq(name == :upstream_error ? "temporary" : "invalid_response")
      }
    end
  end

  it "refuses a response pretending to be complete past the page, row or byte budget" do
    stub_const("ModelDiscovery::MAX_PAGES", 1)
    stub_const("ModelDiscovery::MAX_ROWS", 1)
    stub_const("ModelDiscovery::MAX_BYTES", 250)
    [
      { models: [ { name: "models/first" } ], nextPageToken: "next" }.to_json,
      { models: [ { name: "models/first" }, { name: "models/second" } ] }.to_json,
      "X" * 251
    ].each do |body|
      stubs.get("/v1beta/models") { [ 200, {}, body ] }

      expect { described_class.list(provider: "gemini", api_key: "gemini-list-test") }
        .to raise_error(ModelDiscovery::Error) { |error| expect(error.category).to eq("invalid_response") }
    end
  end

  it "bounds the entire operation, including while a page is still being read" do
    stub_const("ModelDiscovery::TOTAL_SECONDS", 0.01)
    stubs.get("/v1/models") do
      sleep(0.1)
      [ 200, {}, { object: "list", data: [] }.to_json ]
    end

    expect { described_class.list(provider: "openai", api_key: openai_key) }
      .to raise_error(ModelDiscovery::Error) { |error| expect(error.category).to eq("temporary") }
  end

  it "keeps redirects, provider response bodies and connection causes out of the error" do
    { 302 => "invalid_response", 401 => "authentication", 403 => "forbidden", 429 => "rate_limited" }.each do |status, category|
      stubs.get("/v1/models") { [ status, { "Location" => "https://example.com" }, "echo #{openai_key}" ] }
      expect { described_class.list(provider: "openai", api_key: openai_key) }
        .to raise_error(ModelDiscovery::Error) { |error|
          expect(error.category).to eq(category)
          expect(error.message).not_to include(openai_key)
          expect(error.cause).to be_nil
        }
    end
    stubs.get("/v1/models") { raise Faraday::ConnectionFailed, openai_key }
    expect { described_class.list(provider: "openai", api_key: openai_key) }
      .to raise_error(ModelDiscovery::Error) { |error|
        expect(error.category).to eq("temporary")
        expect(error.message).not_to include(openai_key)
        expect(error.cause).to be_nil
      }
  end

  it "recognizes Gemini's invalid-key response without passing the body into the error" do
    stubs.get("/v1beta/models") do
      error = { message: "private-key", details: [ { "@type" => "type.googleapis.com/google.rpc.ErrorInfo", reason: "API_KEY_INVALID" } ] }
      [ 400, {}, { error: error }.to_json ]
    end

    expect { described_class.list(provider: "gemini", api_key: "private-key") }
      .to raise_error(ModelDiscovery::Error) { |error|
        expect(error.category).to eq("authentication")
        expect(error.message).not_to include("private-key")
      }
  end

  it "rejects an OpenAI list that advertises further pages without a known paging contract" do
    stubs.get("/v1/models") { [ 200, {}, { object: "list", data: [], has_more: true }.to_json ] }

    expect { described_class.list(provider: "openai", api_key: openai_key) }.to raise_error(ModelDiscovery::Error)
  end

  it "reads streamed chunks when the adapter returns an empty body after streaming" do
    stubs.get("/v1/models") do |request|
      body = { object: "list", data: [ { id: "streamed-model", object: "model" } ] }.to_json
      request.request.on_data.call(body, body.bytesize, request)
      [ 200, {}, "" ]
    end

    expect(described_class.list(provider: "openai", api_key: openai_key)).to eq([ { "id" => "streamed-model" } ])
  end

  it "aborts a hostile streaming response before buffering its oversized chunk" do
    tiny_limit = 12
    stubs.get("/v1/models") do |request|
      expect(request.request.on_data).to be_present
      request.request.on_data.call("12345678", 8, request)
      request.request.on_data.call("12345678", 16, request)
      raise "oversized chunk was buffered"
    end
    stub_const("ModelDiscovery::MAX_BYTES", tiny_limit)

    expect { described_class.list(provider: "openai", api_key: openai_key) }
      .to raise_error(ModelDiscovery::Error) { |error| expect(error.category).to eq("invalid_response") }
  end

  it "does not apply the native metadata to blocked or malformed IDs and discards returned bearer text" do
    stubs.get("/v1beta/models") do
      [ 200, {}, { models: [ { name: "models/okay", displayName: "echo sk-proj-gemini-saved-value" } ] }.to_json ]
    end
    expect(described_class.list(provider: "gemini", api_key: "sk-proj-gemini-saved-value")).to eq([ { "id" => "okay" } ])

    stubs.get("/v1/models") { [ 200, {}, { object: "list", data: [ { id: openai_key, object: "model" } ] }.to_json ] }
    expect { described_class.list(provider: "openai", api_key: openai_key) }.to raise_error(ModelDiscovery::Error)
  end
end
