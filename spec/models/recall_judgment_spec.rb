require "rails_helper"

RSpec.describe RecallJudgment do
  let(:clean) { { "choice_id" => "b", "ambiguous" => false, "hints_at_exercise" => false } }

  it "accepts a question only when the blind pick matches the key and nothing is flagged" do
    expect(described_class.parse(clean).accepts?("b")).to be(true)
    expect(described_class.parse(clean).accepts?("a")).to be(false)
    expect(described_class.parse(clean.merge("ambiguous" => true)).accepts?("b")).to be(false)
    expect(described_class.parse(clean.merge("hints_at_exercise" => true)).accepts?("b")).to be(false)
  end

  [ {}, { "choice_id" => "e" }, { "ambiguous" => "no" }, { "extra" => true } ].each do |change|
    it "refuses a malformed verdict #{change.inspect}" do
      raw = change.empty? ? clean.except("choice_id") : clean.merge(change)
      expect(described_class.parse(raw)).to be_nil
    end
  end

  it "asks for exactly the fields it parses" do
    expect(described_class.schema).to eq(VerdictSchema.closed_object({
      "choice_id" => { "type" => "string", "enum" => RecallGeneratedQuestion::CHOICE_IDS },
      "ambiguous" => { "type" => "boolean" }, "hints_at_exercise" => { "type" => "boolean" }
    }))
  end
end
