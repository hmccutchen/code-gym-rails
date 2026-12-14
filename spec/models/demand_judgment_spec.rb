require "rails_helper"

RSpec.describe DemandJudgment do
  let(:kind) { ExerciseSection::CodeReview }
  let(:section) { { "snippet" => "orders.each { |order| order.customer.name }", "question" => "Explain the consequence and a fix.", "concept" => "n_plus_one" } }
  let(:raw) { { "status" => "matches", "artifact_quote" => "order.customer.name", "reason" => "Following each association access is required to explain the repeated queries." } }

  it "selects kept-pass evidence only with corroboration for a blind-solved kind" do
    verdict = JudgeVerdict.new(status: :keep, demand_judgment: raw)
    expect(described_class.from_pass(kind: kind, verdict: verdict, matched: nil)).to eq(raw)
    expect(described_class.from_pass(kind: ExerciseSection::DesignComparison, verdict: verdict, matched: true)).to eq(raw)
    [ nil, false ].each do |matched|
      expect(described_class.from_pass(kind: ExerciseSection::DesignComparison, verdict: verdict, matched: matched)).to be_nil
    end
    expect(described_class.from_pass(kind: kind, verdict: "timeout", matched: nil)).to be_nil
    expect(described_class.from_pass(kind: kind, verdict: JudgeVerdict.new(status: :edit, demand_judgment: raw), matched: nil)).to be_nil
  end

  context "with an arranged Design Comparison" do
    let(:comparison) { ExerciseSection::DesignComparison }
    let(:task) do
      { "scenario" => "Each customer supplies a new pricing policy every month. Orders currently use the shown discount policy.", "question" => "Which design fits this constraint?",
        "piece_a" => "class DiscountPolicy\n  def price(order) = order.total * 0.9\nend\ndef price(order) = order.policy.price(order)", "piece_b" => "module Pricing\n  def self.calculate(order) = order.total * 0.9\nend\ndef price(order) = Pricing.calculate(order)",
        "answer_key" => { "better" => "a", "deciding_fact" => "PRIVATE FACT", "principle" => "PRIVATE PRINCIPLE", "why_other_fails" => "PRIVATE COST" } }
    end
    let(:result) { raw.merge("artifact_quote" => "new pricing policy", "reason" => "The task requires connecting the changing requirement to the extension boundary.") }
    let(:notes) { { "demand_modes" => { "design_comparison" => "design_comparison" } } }

    it "binds the public A/B artifact to its captured mode and definition" do
      saved = described_class.read(result, kind: comparison, section: task, rung: "senior", mode: :design_comparison)
      expect(saved).to include("mode" => "design_comparison", "version" => 2)
      expect(described_class.verified(saved, kind: comparison, section: task, rung: "senior", notes: notes)).to eq(saved)
      [ task.merge("piece_a" => "changed public code"), task.merge("question" => "Changed constraint?") ].each do |changed|
        expect(described_class.verified(saved, kind: comparison, section: changed, rung: "senior", notes: notes)).to be_nil
      end
      expect(described_class.verified(saved, kind: comparison, section: task, rung: "senior")).to be_nil
      expect(described_class.read(result, kind: comparison, section: task, rung: "senior")).to be_nil
      expect(described_class.verified(saved.merge("version" => 1), kind: comparison, section: task, rung: "senior", notes: notes)).to be_nil
      expect(described_class.verified(saved, kind: comparison, section: task, rung: "senior", notes: { "demand_modes" => { "design_comparison" => "challenge" } })).to be_nil
    end

    it "accepts unique public code citations and rejects hidden, ambiguous or unarranged artifacts" do
      [ "order.policy.price(order)", "Pricing.calculate(order)", "fits this constraint" ].each do |quote|
        expect(described_class.read(result.merge("artifact_quote" => quote), kind: comparison, section: task, rung: "senior", mode: :design_comparison)).to be_present
      end
      expect(described_class.read(result.merge("artifact_quote" => "PRIVATE FACT"), kind: comparison, section: task, rung: "senior", mode: :design_comparison)).to be_nil
      expect(described_class.read(result, kind: comparison, section: task.merge("question" => "Explain the new pricing policy"), rung: "senior", mode: :design_comparison)).to be_nil
      [ "piece_a", "piece_b", "question" ].each do |field|
        [ nil, "", "  ", 42 ].each do |missing|
          expect(comparison.demand_supported?(task.merge(field => missing), mode: :design_comparison)).to be(false)
        end
      end
      expect(comparison.demand_supported?(task.except("piece_a", "piece_b").merge("better_piece" => "private order"), mode: :design_comparison)).to be(false)
      expect(comparison.judge_visible(task).to_json).not_to include("PRIVATE", '"better"')
    end
  end

  context "with an ordinary Coding Challenge" do
    let(:challenge_kind) { ExerciseSection::Challenge }
    let(:task) do
      { "question" => "Return a new array of unique identifiers without changing the input.",
        "starter_code" => "def unique_ids(records)\nend", "scenario" => "Import incoming records.",
        "answer_key" => { "solution" => "PRIVATE CHALLENGE KEY" } }
    end
    let(:result) { raw.merge("artifact_quote" => "without changing the input", "reason" => "The implementation must preserve caller data while deriving unique identifiers.") }
    let(:notes) { { "demand_modes" => { "challenge" => "challenge" } } }

    it "binds public requirements to its captured mode and final artifact" do
      saved = described_class.read(result, kind: challenge_kind, section: task, rung: "mid_level", mode: :challenge)
      expect(saved).to include("mode" => "challenge", "version" => 2)
      expect(described_class.verified(saved, kind: challenge_kind, section: task, rung: "mid_level", notes: notes)).to eq(saved)
      expect(described_class.verified(saved, kind: challenge_kind, section: task.merge("question" => "A different requirement."), rung: "mid_level", notes: notes)).to be_nil
      expect(described_class.verified(saved, kind: challenge_kind, section: task, rung: "mid_level")).to be_nil
      expect(described_class.verified(saved, kind: challenge_kind, section: task, rung: "mid_level", notes: { "demand_modes" => { "challenge" => "plan_review" } })).to be_nil
      expect(described_class.read(result, kind: challenge_kind, section: task, rung: "mid_level")).to be_nil
    end

    it "supports a requirements-only task and a public starter citation" do
      [ task.except("starter_code"), task.merge("starter_code" => "") ].each do |public_task|
        expect(described_class.read(result, kind: challenge_kind, section: public_task, rung: "mid_level", mode: :challenge)).to be_present
      end
      expect(described_class.read(result.merge("artifact_quote" => "unique_ids(records)"), kind: challenge_kind, section: task, rung: "mid_level", mode: :challenge)).to be_present
      [ nil, "", "  ", 42 ].each do |question|
        expect(challenge_kind.demand_supported?(task.merge("question" => question), mode: :challenge)).to be(false)
      end
    end

    it "rejects private and ambiguous citations" do
      expect(described_class.read(result.merge("artifact_quote" => "PRIVATE CHALLENGE KEY"), kind: challenge_kind, section: task, rung: "mid_level", mode: :challenge)).to be_nil
      expect(described_class.read(result, kind: challenge_kind, section: task.merge("scenario" => "Import records without changing the input"), rung: "mid_level", mode: :challenge)).to be_nil
      expect(challenge_kind.judge_visible(task).to_json).not_to include("PRIVATE CHALLENGE KEY")
    end
  end

  it "binds ordinary plan reasoning without exposing its planted key" do
    plan = { "plan_excerpt" => "Copy customer records into the public reporting database before removing private fields.",
      "question" => "Evaluate this plan against the privacy requirement.", "answer_key" => { "flaws" => [ { "flaw" => "PRIVATE KEY" } ] } }
    result = raw.merge("artifact_quote" => "public reporting database")
    saved = described_class.read(result, kind: ExerciseSection::PlanReview, section: plan, rung: "senior", mode: :plan_review)
    expect(saved).to include("mode" => "plan_review", "version" => 2)
    notes = { "demand_modes" => { "plan_review" => "plan_review" } }
    expect(described_class.verified(saved, kind: ExerciseSection::PlanReview, section: plan, rung: "senior", notes: notes)).to eq(saved)
    expect(described_class.verified(saved, kind: ExerciseSection::PlanReview, section: plan, rung: "senior")).to be_nil
    expect(described_class.read(result, kind: ExerciseSection::PlanReview, section: plan, rung: "senior")).to be_nil
    expect(described_class.read(result.merge("artifact_quote" => "PRIVATE KEY"), kind: ExerciseSection::PlanReview, section: plan, rung: "senior", mode: :plan_review)).to be_nil
    expect(described_class.read(result, kind: ExerciseSection::PlanReview, section: plan.merge("question" => "Evaluate the public reporting database"), rung: "senior", mode: :plan_review)).to be_nil
    expect(ExerciseSection::PlanReview.judge_visible(plan).to_json).not_to include("PRIVATE KEY")
  end

  %i[application_code test_file schema_review].each do |mode|
    it "binds #{mode} to independent captured notes while preserving legacy application records" do
      saved = described_class.read(raw, kind: kind, section: section, rung: "mid_level", mode: mode)
      notes = { "demand_modes" => { "code_review" => mode.to_s } }
      [ nil, "malformed", { "code_review" => nil }, { "code_review" => true } ].each do |capture|
        expect(described_class.verified(saved, kind: kind, section: section, rung: "mid_level", notes: { "demand_modes" => capture })).to be_nil
      end
      expect(saved).to include("mode" => mode.to_s, "version" => 2)
      expect(described_class.verified(saved.merge("mode" => "other"), kind: kind, section: section, rung: "mid_level", notes: notes)).to be_nil
      expect(described_class.verified(saved.merge("version" => 1), kind: kind, section: section, rung: "mid_level", notes: notes)).to be_nil
      expect(described_class.verified(saved, kind: kind, section: section, rung: "mid_level", notes: notes)).to eq(saved)
      expect(described_class.verified(saved, kind: kind, section: section, rung: "mid_level")).to be_nil
      expect(described_class.verified(saved, kind: kind, section: section, rung: "mid_level", notes: { "demand_modes" => { "code_review" => "invented" } })).to be_nil
    end
  end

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
    expect(kind.demand_supported?(section, mode: :test_file)).to be(true)
    expect(kind.demand_supported?(section, mode: :schema_review)).to be(true)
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
