require "rails_helper"

RSpec.describe ModelCompatibility do
  let(:id) { "future-model-123" }
  let(:today) { Date.new(2026, 12, 6) }
  let(:native) { { "id" => id } }
  let(:public_metadata) do
    {
      "name" => "Future model",
      "input_modalities" => [ "text", "image" ],
      "output_modalities" => [ "text" ],
      "capabilities" => [ "structured_output", "reasoning" ],
      "context_window" => 1_000_000,
      "max_output_tokens" => 64_000,
      "reasoning_options" => [ { "type" => "effort", "values" => [ "none", "low" ] } ],
      "source" => "rubyllm"
    }
  end
  let(:claude_native) do
    native.merge("lifecycle" => "active", "structured_outputs" => true,
                 "max_input_tokens" => 200_000, "max_output_tokens" => 64_000,
                 "thinking_modes" => { "disabled" => true, "between_tools" => false })
  end

  def snapshot(provider, entries = [ native ], public_entries: { id => public_metadata }, **options)
    described_class.snapshot(provider, entries, public_entries: public_entries, today: today, **options)
  end

  it "uses positive native Messages evidence for a new Claude model without relying on an ID list" do
    entry = snapshot("anthropic", [ claude_native ], public_entries: nil).sole

    expect(entry).to include("id" => id, "status" => "compatible")
    expect(entry.fetch("routes").keys).to match_array(CallProfiles::BY_PURPOSE.values.pluck(:responsibility).uniq.map(&:to_s))
    expect(described_class.usable_route(entry, :judging, today: today)).to eq("thinking" => { "type" => "disabled" })
  end

  it "keeps a Claude model without thinking-off support available for uncapped purposes only" do
    model = claude_native.merge("thinking_modes" => { "disabled" => false, "between_tools" => false })
    entry = snapshot("anthropic", [ model ]).sole

    expect(described_class.usable_route(entry, :generation, today: today)).to eq({})
    expect(described_class.usable_route(entry, :judging, today: today)).to be_nil
    expect(described_class.usable_route(entry, :grading, today: today)).to be_nil
  end

  it "treats Anthropic retirement dates on deprecated models as advisory" do
    model = claude_native.merge("lifecycle" => "deprecated", "shutdown_at" => "2026-12-05T23:00:00Z")
    entry = snapshot("anthropic", [ model ]).sole

    expect(entry).to include("status" => "compatible", "deprecated" => true)
    expect(described_class.usable_route(entry, :judging, today: today)).to be_present
    retired = snapshot("anthropic", [ model.except("shutdown_at").merge("lifecycle" => "retired") ]).sole
    expect(retired).to include("status" => "retired")
    expect(described_class.usable_route(retired, :generation, today: today)).to be_nil
  end

  it "keeps OpenAI unknown without an exact Responses capability match" do
    entry = snapshot("openai", endpoint_entries: { "other-model" => true }).sole

    expect(entry).to include("status" => "unverified", "reason" => "endpoint_unverified")
    expect(described_class.usable_route(entry, :generation, today: today)).to be_nil
  end

  it "admits a new OpenAI ID when native availability and exact public evidence line up" do
    public = { id => public_metadata, "public-only" => public_metadata }
    entries = snapshot("openai", public_entries: public, endpoint_entries: { id => true, "public-only" => true })

    expect(entries.pluck("id")).to eq([ id ])
    expect(described_class.usable_route(entries.sole, :generation, today: today)).to eq("effort" => "low")
    expect(described_class.usable_route(entries.sole, :judging, today: today)).to eq("effort" => "none")
  end

  it "omits OpenAI reasoning controls only when non-reasoning behavior is known" do
    metadata = public_metadata.merge("reasoning" => false, "reasoning_options" => [])
    entry = snapshot("openai", public_entries: { id => metadata }, endpoint_entries: { id => true }).sole

    expect(described_class.usable_route(entry, :judging, today: today)).to eq({})
    unknown = snapshot("openai", public_entries: { id => metadata.except("reasoning") }, endpoint_entries: { id => true }).sole
    expect(described_class.usable_route(unknown, :judging, today: today)).to be_nil
  end

  it "does not confuse general text generation with verified judging format support" do
    model = public_metadata.merge("capabilities" => [ "reasoning" ])
    entry = snapshot("openai", public_entries: { id => model }, endpoint_entries: { id => true }).sole

    expect(entry).to include("status" => "compatible")
    expect(described_class.usable_route(entry, :generation, today: today)).to be_present
    expect(described_class.usable_route(entry, :judging, today: today)).to be_nil
  end

  it "distinguishes definite incompatibility and native scheduled shutdown from missing metadata" do
    incompatible = snapshot("openai", endpoint_entries: { id => false }).sole
    expect(incompatible).to include("status" => "incompatible", "reason" => "endpoint_unsupported")

    announced = snapshot("openai", [ native.merge("shutdown_at" => "2026-12-07") ], endpoint_entries: { id => true }).sole
    expect(announced).to include("status" => "compatible", "deprecated" => true)
    expect(described_class.usable_route(announced, :judging, today: today + 1)).to be_nil
  end

  it "keeps Gemini generateContent-only metadata unverified for Interactions" do
    model = native.merge("supported_generation_methods" => [ "generateContent" ], "thinking" => true)
    public = public_metadata.merge("reasoning_options" => [ { "type" => "effort", "values" => [ "minimal" ] } ])
    entry = snapshot("gemini", [ model ], public_entries: { id => public }).sole

    expect(entry).to include("status" => "unverified", "reason" => "endpoint_unverified")
    expect(described_class.usable_route(entry, :generation, today: today)).to be_nil
  end

  it "uses only an evidenced Gemini reasoning level and leaves low-only models out of capped groups" do
    model = native.merge("supported_generation_methods" => [ "generateContent" ], "thinking" => true)
    normal = snapshot("gemini", [ model ], endpoint_entries: { id => true }).sole
    minimal = public_metadata.merge("reasoning_options" => [ { "type" => "effort", "values" => [ "minimal", "low" ] } ])
    bounded = snapshot("gemini", [ model ], public_entries: { id => minimal }, endpoint_entries: { id => true }).sole

    expect(described_class.usable_route(normal, :generation, today: today)).to eq({})
    expect(described_class.usable_route(normal, :judging, today: today)).to be_nil
    expect(described_class.usable_route(bounded, :judging, today: today)).to eq("thinking_level" => "minimal")
  end

  it "rejects an incompatible modality even when rich endpoint evidence is present" do
    metadata = public_metadata.merge("output_modalities" => [ "audio" ])
    entry = snapshot("openai", public_entries: { id => metadata }, endpoint_entries: { id => true }).sole

    expect(entry).to include("status" => "incompatible", "reason" => "non_text")
  end

  it "leaves mixed text and media output unverified without evidence of a text-only response" do
    metadata = public_metadata.merge("output_modalities" => [ "text", "audio" ])
    entry = snapshot("gemini", public_entries: { id => metadata }, endpoint_entries: { id => true }).sole

    expect(entry).to include("status" => "unverified", "reason" => "text_output_unverified")
    expect(described_class.usable_route(entry, :generation, today: today)).to be_nil
  end

  it "keeps verified evidence through outages but applies new definitive native incompatibility" do
    entry = snapshot("openai", endpoint_entries: { id => true }).sole
    recovered = snapshot("openai", public_entries: nil, previous_entries: [ entry ]).sole
    changed = snapshot("openai", [ native.merge("max_input_tokens" => 4_096) ],
                       public_entries: nil, previous_entries: [ recovered ]).sole

    expect(described_class.usable_route(recovered, :judging, today: today)).to be_present
    expect(changed).to include("status" => "incompatible", "reason" => "token_limits")
  end

  it "keeps a confirmed inference denial across advertisements until native retirement or a fresh credential" do
    previous = snapshot("anthropic", [ claude_native ]).sole
    denied = previous.merge("status" => "unavailable", "reason" => "access_denied", "routes" => {})
    advertised = snapshot("anthropic", [ claude_native ], previous_entries: [ denied ]).sole
    missing = snapshot("anthropic", [], previous_entries: [ advertised ], keep_ids: [ id ]).sole
    reappearing = snapshot("anthropic", [ claude_native ], previous_entries: [ missing ]).sole
    retired = snapshot("anthropic", [ claude_native.merge("lifecycle" => "retired") ], previous_entries: [ reappearing ]).sole

    expect(advertised).to include("status" => "unavailable", "reason" => "access_denied")
    expect(reappearing).to include("status" => "unavailable", "reason" => "access_denied", "routes" => {})
    expect(retired).to include("status" => "retired", "reason" => "retired")
    expect(previous).to include("status" => "compatible")
  end

  it "marks a disappeared model unavailable or retains definitive retirement without usable routes" do
    previous = snapshot("anthropic", [ claude_native ]).sole
    disappeared = snapshot("anthropic", [], previous_entries: [ previous ]).sole
    expect(disappeared).to include("status" => "unavailable", "routes" => {})
    expect(snapshot("anthropic", [], previous_entries: [ disappeared ], keep_ids: [ id ]).sole).to include("status" => "unavailable")

    retired = snapshot("anthropic", [ claude_native.merge("lifecycle" => "retired") ]).sole
    expect(snapshot("anthropic", [], previous_entries: [ retired ]).sole).to include("status" => "retired", "routes" => {})
  end
end
