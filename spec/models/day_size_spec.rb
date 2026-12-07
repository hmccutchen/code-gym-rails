require "rails_helper"

RSpec.describe DaySize do
  it "starts a new session with one exercise and no setting or gate" do
    decision = described_class.initial

    expect(decision).to have_attributes(count: 1, reason: :single, setting: nil, gate: nil)
    expect(decision.diagnostics).to eq(count: 1, reason: :single, setting: nil, gate: nil)
  end
end
