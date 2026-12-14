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

  %w[challenge design_comparison].each do |kind|
    it "appends and clears #{kind} capture without changing another kind's evidence" do
      original = { "demand_modes" => { "code_review" => "application_code" }, "demand_judgments" => { "code_review" => { "kept" => true } } }
      exercise = Struct.new(:plan_notes).new(original)
      addition = PracticeGeneration::Addition.allocate
      addition.instance_variable_set(:@judged, Struct.new(:plan_notes).new({ "demand_modes" => { kind => kind },
        "demand_judgments" => { kind => { "fresh" => true } } }))
      appended = addition.send(:appended_notes, exercise, kind, nil)
      expect(appended.fetch("demand_modes")).to eq("code_review" => "application_code", kind => kind)
      expect(appended.fetch("demand_judgments")).to eq("code_review" => { "kept" => true }, kind => { "fresh" => true })
      exercise.plan_notes = appended
      addition.instance_variable_set(:@judged, Struct.new(:plan_notes).new({}))
      expect(addition.send(:appended_notes, exercise, kind, nil)).to eq(original.merge("kind_rungs" => {}))
      expect(original.fetch("demand_judgments")).not_to have_key(kind)
    end
  end

  it "clears a replaced kind's observation when the new generation has none" do
    exercise = Struct.new(:plan_notes).new({ "demand_judgments" => { "code_review" => { "old" => true } } })
    addition = PracticeGeneration::Addition.allocate
    addition.instance_variable_set(:@judged, Struct.new(:plan_notes).new({}))
    expect(addition.send(:appended_notes, exercise, "code_review", nil)).not_to have_key("demand_judgments")
  end
end
