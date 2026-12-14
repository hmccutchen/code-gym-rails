require "rails_helper"

RSpec.describe DemandJudgment do
  let(:kind) { ExerciseSection::CodeReview }
  let(:section) { { "snippet" => "orders.each { |order| order.customer.name }", "question" => "Explain the consequence and a fix.", "concept" => "n_plus_one" } }
  let(:raw) { { "status" => "matches", "artifact_quote" => "order.customer.name", "reason" => "Following each association access is required to explain the repeated queries." } }

  it "binds the independent judgment to the public task and requested definition" do
    saved = described_class.read(raw, kind: kind, section: section, rung: "mid_level")
    expect(saved).to include("status" => "matches", "rung" => "mid_level", "version" => 1)
    expect(described_class.verified(saved, kind: kind, section: section, rung: "mid_level")).to eq(saved)
    expect(described_class.verified(saved, kind: kind, section: section.merge("question" => "Where is the repeated query?"), rung: "mid_level")).to be_nil
    expect(described_class.verified(saved, kind: kind, section: section, rung: "senior")).to be_nil
    expect(described_class.verified(saved.merge("mode" => "test_file"), kind: kind, section: section, rung: "mid_level")).to be_nil
    expect(described_class.verified(saved.merge("version" => 999), kind: kind, section: section, rung: "mid_level")).to be_nil
    expect(described_class.verified(saved.merge("definition" => "invented"), kind: kind, section: section, rung: "mid_level")).to be_nil
  end

  it "accepts a source-backed application snippet without borrowing finding eligibility" do
    saved = described_class.read(raw, kind: kind, section: section.merge("source" => "curated/source.rb"), rung: "mid_level")
    expect(saved).to include("status" => "matches")
  end

  it "rejects a citation shared by public fields even when one field has a unique occurrence" do
    repeated = section.merge("snippet" => "order.customer.name; order.customer.name", "question" => "Explain order.customer.name")
    expect(described_class.read(raw, kind: kind, section: repeated, rung: "mid_level")).to be_nil
  end

  it "defaults unsupported kinds to no demand capability" do
    expect(ExerciseSection::Pattern.demand_supported?(section, mode: :application_code)).to be(false)
    expect(kind.demand_supported?(section, mode: :test_file)).to be(false)
    expect(kind.demand_supported?(section, mode: :schema_review)).to be(false)
  end

  it "abstains on unsupported or invented optional evidence" do
    [ raw.merge("status" => "mastered"), raw.merge("artifact_quote" => "invented artifact"), raw.merge("reason" => ""), raw.merge("rung" => "senior") ].each do |value|
      expect(described_class.read(value, kind: kind, section: section, rung: "mid_level")).to be_nil
    end
    expect(described_class.read(raw, kind: kind, section: section.merge("purpose" => "Find the bug"), rung: "mid_level")).to be_nil
  end

  it "does not turn invalid optional evidence into an ordinary judge failure" do
    valid = JudgeVerdict.parse({ "status" => "keep", "demand" => raw }, kind: kind, section: section, rung: "senior", assess_demand: true)
    expect(valid.demand_judgment).to include("status" => "matches")
    verdict = JudgeVerdict.parse({ "status" => "keep", "demand" => raw.merge("artifact_quote" => "invented citation") },
      kind: kind, section: section, rung: "senior", assess_demand: true)
    expect(verdict.status).to eq(:keep)
    expect(verdict.demand_judgment).to be_nil
  end

  it "ignores malformed historical optional maps" do
    [ nil, [], { "demand_judgments" => "bad" }, { "demand_judgments" => [] } ].each do |notes|
      expect(described_class.entries(notes)).to eq({})
    end
  end

  it "records uncertainty without a supporting claim" do
    saved = described_class.read({ "status" => "uncertain", "artifact_quote" => "", "reason" => "The stated constraint leaves the required tradeoff unclear." }, kind: kind, section: section, rung: "senior")
    expect(saved).to include("status" => "uncertain")
  end

  it "uses the judge's one public projection for artifact identity" do
    allow(kind).to receive(:judge_hidden_fields).and_return([ "private_context" ])
    stamps = ProblemSetIngest::SERVER_STAMPS.index_with { "SENTINEL" }
    task = section.merge(stamps).merge("answer_key" => { "issue" => "SENTINEL" }, "private_context" => "SENTINEL")
    public_task = kind.judge_visible(task)
    expect(public_task).to eq(section)
    expect(SectionJudgePrompt.visible(kind, task)).to eq(public_task)
    saved = described_class.read(raw, kind: kind, section: task, rung: "mid_level")
    expect(saved.fetch("artifact_digest")).to eq(FindingCriterion.digest(public_task))
  end

  it "keeps private key and server stamps outside the artifact identity" do
    saved = described_class.read(raw, kind: kind, section: section, rung: "mid_level")
    expect(described_class.verified(saved, kind: kind, section: section.merge("answer_key" => { "issue" => "private" }, "pitched_at" => "mid_level"), rung: "mid_level")).to eq(saved)
  end
end
