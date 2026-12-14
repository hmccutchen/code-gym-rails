require "rails_helper"

RSpec.describe "Demand observation notes on an addition" do
  it "preserves another kind and replaces only the generated kind's stale observation" do
    saved = { "demand_modes" => { "code_review" => "application_code", "pattern" => "other" }, "demand_judgments" => { "code_review" => { "old" => true }, "pattern" => { "other" => true } } }
    exercise = Struct.new(:plan_notes).new(saved)
    addition = PracticeGeneration::Addition.allocate
    addition.instance_variable_set(:@judged, Struct.new(:plan_notes).new({ "demand_modes" => { "code_review" => "test_file" }, "demand_judgments" => { "code_review" => { "fresh" => true } } }))
    notes = addition.send(:appended_notes, exercise, "code_review", nil)
    expect(notes.fetch("demand_judgments")).to eq("code_review" => { "fresh" => true }, "pattern" => { "other" => true })
    expect(notes.fetch("demand_modes")).to eq("code_review" => "test_file", "pattern" => "other")
    expect(saved.dig("demand_judgments", "code_review")).to eq("old" => true)
  end

  it "clears a replaced kind's observation when the new generation has none" do
    exercise = Struct.new(:plan_notes).new({ "demand_judgments" => { "code_review" => { "old" => true } } })
    addition = PracticeGeneration::Addition.allocate
    addition.instance_variable_set(:@judged, Struct.new(:plan_notes).new({}))
    expect(addition.send(:appended_notes, exercise, "code_review", nil)).not_to have_key("demand_judgments")
  end
end
