require "rails_helper"

RSpec.describe NoteQuestion do
  it "renders every supported historical question" do
    expect(described_class.saved_text("cleared:pattern")).to eq("You started over with the thinking partner on Pattern of the Month. What made you start again?")
    expect(described_class.saved_text("duck_turns:design_comparison")).to eq("You asked the thinking partner about Design Comparison. What was unclear at first?")
    expect(described_class.saved_text("too_hard:pattern")).to eq("You rated Pattern of the Month too hard. Which part did you get stuck on?")
    expect(described_class.saved_text("skipped:design_comparison")).to eq("You skipped Design Comparison. What would you have needed to start it?")
  end

  it "shows the generic question when a historical key is unavailable" do
    expect(described_class.saved_text(nil)).to eq("What was the hardest part of today's set?")
    expect(described_class.saved_text("hardest")).to eq(described_class.saved_text(nil))
  end

  it "reads a stored key back into the question it was written to, and nothing else" do
    expect(described_class.parse("duck_turns:pattern")).to eq(described_class::Pick.new(rule: "duck_turns", section: "pattern"))
    expect(described_class.parse("hardest")).to eq(described_class::Pick.new(rule: "hardest", section: nil))
    [ nil, "", "duck_turns", "duck_turns:nope", "hardest:pattern", "other:pattern" ].each do |stored|
      expect(described_class.parse(stored)).to be_nil, "#{stored.inspect} parsed"
    end
  end
end
