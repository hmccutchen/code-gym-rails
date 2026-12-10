require "rails_helper"

RSpec.describe DebuggingStages do
  let(:response) { DailyResponse.new }
  let(:stage) { { "answer" => "Check whether the job ran twice.", "frozen_at" => "2026-12-10T10:00:00Z" } }

  it "reads no frozen stage from an empty column" do
    expect(response.debugging_stages).to eq({})
    expect(response.frozen_debugging_stages("debugging")).to eq([])
    expect(response.frozen_debugging_stage_count("debugging")).to eq(0)
  end

  it "reads the frozen stages of one section in order" do
    later = stage.merge("answer" => "The retry has no idempotency key.")
    response.debugging_stages = { "debugging" => [ stage, later ] }

    expect(response.frozen_debugging_stages("debugging")).to eq([ stage, later ])
    expect(response.frozen_debugging_stage_count(:debugging)).to eq(2)
  end

  it "stops at the first entry it cannot read, so a later stage never counts without the earlier one" do
    response.debugging_stages = { "debugging" => [ stage, { "answer" => 3 }, stage ] }

    expect(response.frozen_debugging_stages("debugging")).to eq([ stage ])
  end

  it "reads a malformed column as no stages" do
    [ { "debugging" => "text" }, { "debugging" => { "answer" => "x" } }, [] ].each do |value|
      response.debugging_stages = value
      expect(response.frozen_debugging_stages("debugging")).to eq([])
    end
  end

  it "reads no stages when the loaded schema has no column yet" do
    allow(response).to receive(:has_attribute?).and_call_original
    allow(response).to receive(:has_attribute?).with(:debugging_stages).and_return(false)

    expect(response.frozen_debugging_stages("debugging")).to eq([])
  end
end
