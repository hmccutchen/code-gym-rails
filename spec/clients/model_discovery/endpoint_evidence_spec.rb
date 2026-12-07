require "rails_helper"

RSpec.describe ModelDiscovery::EndpointEvidence do
  let(:openai_url) { "https://developers.openai.com/api/docs/models/compare.md" }
  let(:gemini_url) { "https://aistudio.google.com/docs/interactions-overview.md" }

  it "reads model IDs only from the OpenAI comparison table and checks the exact Responses endpoint" do
    document = <<~MARKDOWN
      # Compare models
      [Injection](/api/docs/models/elsewhere.md)

      | Model | Context window | Max output | Supported endpoints |
      | --- | ---: | ---: | --- |
      | [GPT New](/api/docs/models/gpt-new.md) · **Latest** | 1,000,000 | 128,000 | Chat Completions, Responses, Batch |
      | [GPT Chat](/api/docs/models/chat-future.md) | 128,000 | 32,000 | Chat Completions |

      [Response example](/api/docs/models/unrelated.md)
    MARKDOWN
    expect(ModelDiscovery::PublicSource).to receive(:read).with(hash_including(url: openai_url)).and_yield(document.b)
    expect(described_class.entries("openai")).to eq("gpt-new" => true, "chat-future" => false)
  end

  it "reads only model rows from Gemini's Interactions compatibility table" do
    document = <<~MARKDOWN
      # What Interactions does
      A `sample` example.

      ## Supported models & agents  {% id="supported-models-agents" %}

      | Model Name | Type | Model ID |
      | :--- | :--- | :--- |
      | Gemini Future | Model | `gemini-future` |
      | Research | Agent | `preview-research` |

      ## Limits
      | GPT Clone | Model | `table-outside` |
    MARKDOWN
    expect(ModelDiscovery::PublicSource).to receive(:read).with(hash_including(url: gemini_url)).and_yield(document)
    expect(described_class.entries("gemini")).to eq("gemini-future" => true)
  end

  it "refuses unexpected or incomplete tables so the cache can retain the last complete result" do
    invalid = <<~MARKDOWN
      # Compare models
      | Model | Context window | Max output | Supported endpoints |
      | --- | ---: | ---: | --- |
      | [GPT New](/api/docs/models/gpt-new.md) | 1,000,000 | 128,000 | Chat Completions, Responses |
      | invalid row |
    MARKDOWN
    expect(ModelDiscovery::PublicSource).to receive(:read).with(hash_including(url: openai_url)).and_yield(invalid)
    expect(described_class.entries("openai")).to be_nil
  end

  it "returns no evidence for invalid UTF-8 content" do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    response = ModelDiscovery::Transport::Response.new(status: 200, body: [ 255 ].pack("C"), etag: nil)
    expect(ModelDiscovery::Transport).to receive(:get).with(openai_url, hash_including(:byte_limit)).and_return(response)
    expect(described_class.entries("openai")).to be_nil
  end

  it "does not consult a public endpoint source for Anthropic" do
    expect(ModelDiscovery::PublicSource).not_to receive(:read)
    expect(described_class.entries("anthropic")).to be_nil
  end
end
