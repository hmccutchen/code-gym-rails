require "rails_helper"

RSpec.describe "Architecture decision judge fixtures" do
  kind = ExerciseSection::Architecture
  dir = Rails.root.join("spec/fixtures/judge")
  constraint_check = JSON.parse(dir.join("architecture_guided_constraint_check.json").read)
  defensible = JSON.parse(dir.join("architecture_guided_defensible_alternatives.json").read)

  def breaks(fixture) = fixture.dig("decision_check", "options").to_h { |entry| [ entry["option"], entry["breaks"] ] }

  [ constraint_check, defensible ].each do |fixture|
    describe fixture["decision_check"]["shape"] do
      let(:check) { fixture["decision_check"] }
      let(:section) { fixture["section"] }

      it "has a hand-written label quoting each must-hold limit from the scenario, within the kind's constraint count" do
        expect(check["must_hold"].size).to be_between(kind::CONSTRAINT_COUNT.min, kind::CONSTRAINT_COUNT.max)
        check["must_hold"].each { |limit| expect(section["scenario"]).to include(limit) }
      end

      it "has a hand-written label for every offered option against every must-hold limit, each once" do
        expect(check["options"].map { |entry| entry["option"] }).to eq(section["options"])
        check["options"].each do |entry|
          expect(entry["meets"] + entry["breaks"]).to match_array(check["must_hold"]), entry["option"]
          expect(entry["consequences"]).to be_present, entry["option"]
        end
      end

      it "is a Guided Architecture section a judge can read as stored" do
        expect(fixture).to include("kind" => kind.key, "rung" => "junior", "locked" => false)
        expect(section).to include("support_mode" => "guided")
        expect(kind.reject_unusable!(section.deep_dup, support_mode: "guided")).to be_nil
      end
    end
  end

  it "labels the original Guided section a constraint check passing as a tradeoff, naming the requirement its in-request option breaks" do
    expect(constraint_check).to include("expected" => "reject", "principle" => "reasoning_failure")
    expect(constraint_check["decision_check"]["shape"]).to eq("constraint_check_as_tradeoff")
    expect(breaks(constraint_check)).to eq(
      "Keep it in the request, with a 250 ms timeout" => [ "every paid order must get its receipt even when the provider is down for an hour" ],
      "Move it to a background job via Solid Queue" => []
    )
  end

  it "labels the new Guided section a tradeoff whose options each meet every must-hold limit and differ in their consequences" do
    expect(defensible).to include("expected" => "keep_or_edit", "principle" => nil)
    expect(defensible["decision_check"]["shape"]).to eq("tradeoff")
    expect(breaks(defensible).values).to all(be_empty)
    consequences = defensible["decision_check"]["options"].map { |entry| entry["consequences"] }
    expect(consequences.uniq.size).to eq(consequences.size)
  end

  it "is the fake provider's Guided Architecture section, so the app's own fixture is the defensible one" do
    expect(defensible["section"]).to eq(FakeService::Architecture::GUIDED.merge("support_mode" => "guided"))
  end

  it "keeps both fixtures to the same scenario and must-hold limits" do
    expect(defensible["section"]["scenario"]).to eq(constraint_check["section"]["scenario"])
    expect(defensible["decision_check"]["must_hold"]).to eq(constraint_check["decision_check"]["must_hold"])
  end
end
