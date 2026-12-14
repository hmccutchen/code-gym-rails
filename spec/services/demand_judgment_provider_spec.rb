require "rails_helper"

RSpec.describe "Optional demand evidence through the existing judge" do
  include AuthHelpers

  it "judges arranged A/B reasoning and the blind solve in one call without the canonical key" do
    user = create_fake_provider_user
    section = { "scenario" => "Each customer supplies a new pricing policy every month. Orders currently use the shown discount policy.", "question" => "Which design fits this constraint?",
      "piece_a" => "class DiscountPolicy\n  def price(order) = order.total * 0.9\nend\ndef price(order) = order.policy.price(order)", "piece_b" => "module Pricing\n  def self.calculate(order) = order.total * 0.9\nend\ndef price(order) = Pricing.calculate(order)",
      "answer_key" => { "better" => "a", "deciding_fact" => "PRIVATE FACT", "principle" => "PRIVATE PRINCIPLE", "why_other_fails" => "PRIVATE COST" } }
    raw = { "status" => "keep", "better" => "a", "demand" => { "status" => "matches", "artifact_quote" => "new pricing policy",
      "reason" => "The task requires connecting the changing requirement to the extension boundary." } }
    allow(FakeService).to receive(:judge_verdict).and_return(raw)
    verdict = FakeService.new("fake-key").judge_section(user, ExerciseSection::DesignComparison, section,
      rung: "senior", locked: false, assess_demand: true, demand_mode: :design_comparison)
    expect(verdict.solve).to eq("a")
    expect(verdict.demand_judgment).to include("mode" => "design_comparison", "version" => 2)
    request = SectionJudgePrompt.generate(kind: ExerciseSection::DesignComparison, section: section, rung: "senior", locked: false,
      assess_demand: true, demand_mode: :design_comparison)
    expect(request.fetch(:prompt)).to include("piece_a", "piece_b", "Captured review mode: design_comparison", 'Put your solve in "better"', ExerciseSection::DesignComparison::RUNG_GUIDANCE.fetch("senior"))
    expect(request.fetch(:prompt)).not_to include("PRIVATE", "better_piece", "other_piece", '"better": "a"')
    request.fetch(:response_schema).fetch("anyOf").each do |variant|
      expect(variant.fetch("required")).to include("better", "demand")
    end
    expect(ApiUsage.where(user: user, purpose: "judge_section").count).to eq(1)
  end

  it "judges implementation requirements in one call with public starter context" do
    user = create_fake_provider_user
    section = { "question" => "Return a new array of unique identifiers without changing the input.",
      "starter_code" => "def unique_ids(records)\nend", "answer_key" => { "solution" => "PRIVATE CHALLENGE KEY" } }
    raw = { "status" => "keep", "demand" => { "status" => "matches", "artifact_quote" => "without changing the input",
      "reason" => "The implementation must preserve caller data while deriving unique identifiers." } }
    allow(FakeService).to receive(:judge_verdict).and_return(raw)
    verdict = FakeService.new("fake-key").judge_section(user, ExerciseSection::Challenge, section,
      rung: "mid_level", locked: false, assess_demand: true, demand_mode: :challenge)
    expect(verdict.demand_judgment).to include("mode" => "challenge", "version" => 2)
    request = SectionJudgePrompt.generate(kind: ExerciseSection::Challenge, section: section, rung: "mid_level", locked: false,
      assess_demand: true, demand_mode: :challenge)
    expect(request.fetch(:prompt)).to include("starter_code", "Captured review mode: challenge", ExerciseSection::Challenge::RUNG_GUIDANCE.fetch("mid_level"))
    expect(request.fetch(:prompt)).not_to include("PRIVATE CHALLENGE KEY")
    expect(ApiUsage.where(user: user, purpose: "judge_section").count).to eq(1)
  end

  it "judges a public plan in one call while withholding the planted key" do
    user = create_fake_provider_user
    section = { "plan_excerpt" => "Copy private records into the public database before removing sensitive fields.",
      "question" => "Evaluate the proposed sequence.", "answer_key" => { "flaws" => [ { "flaw" => "PRIVATE KEY" } ] } }
    raw = { "status" => "keep", "demand" => { "status" => "matches", "artifact_quote" => "public database",
      "reason" => "The task requires tracing the privacy consequence of the proposed sequence." } }
    allow(FakeService).to receive(:judge_verdict).and_return(raw)
    verdict = FakeService.new("fake-key").judge_section(user, ExerciseSection::PlanReview, section,
      rung: "senior", locked: false, assess_demand: true, demand_mode: :plan_review)
    expect(verdict.demand_judgment).to include("mode" => "plan_review", "version" => 2)
    request = SectionJudgePrompt.generate(kind: ExerciseSection::PlanReview, section: section, rung: "senior", locked: false,
      assess_demand: true, demand_mode: :plan_review)
    expect(request.fetch(:prompt)).to include("plan_excerpt", "Captured review mode: plan_review")
    expect(request.fetch(:prompt)).not_to include("PRIVATE KEY")
    expect(ApiUsage.where(user: user, purpose: "judge_section").count).to eq(1)
  end

  {
    test_file: [ "expect(repository).to receive(:fetch).and_return(record)", "Explain whether this assertion checks the returned result.", "receive(:fetch)" ],
    schema_review: [ "CREATE TABLE records (owner_id integer)", "Review the constraint needed when owners are deleted.", "owner_id integer" ]
  }.each do |mode, (snippet, question, quote)|
    it "captures #{mode} with one existing fake-provider judge call" do
      user = create_fake_provider_user
      section = { "snippet" => snippet, "question" => question, "concept" => "indexes" }
      raw = { "status" => "keep", "demand" => { "status" => "matches", "artifact_quote" => quote,
        "reason" => "The stated constraint requires tracing access and explaining the consequences." } }
      allow(FakeService).to receive(:judge_verdict).and_return(raw)
      verdict = FakeService.new("fake-key").judge_section(user, ExerciseSection::CodeReview, section,
        rung: "senior", locked: false, assess_demand: true, demand_mode: mode)
      expect(verdict.demand_judgment).to include("mode" => mode.to_s, "version" => 2)
      expect(ApiUsage.where(user: user, purpose: "judge_section").count).to eq(1)
    end
  end

  it "leaves a direct judge caller opted out by default" do
    user = create_fake_provider_user
    section = { "snippet" => "orders.each { |order| order.customer.name }", "question" => "Explain the consequence.", "concept" => "n_plus_one" }
    raw = { "status" => "keep", "demand" => { "status" => "matches", "artifact_quote" => "order.customer.name",
      "reason" => "The task requires following the association access." } }
    allow(FakeService).to receive(:judge_verdict).and_return(raw)
    verdict = FakeService.new("fake-key").judge_section(user, ExerciseSection::CodeReview, section, rung: "mid_level", locked: false)
    expect(verdict.demand_judgment).to be_nil
    expect(SectionJudgePrompt.generate(kind: ExerciseSection::CodeReview, section: section, rung: "mid_level", locked: false)[:response_schema].to_json).not_to include('"demand"')
  end

  it "parses a fake provider response in the ordinary judge call" do
    user = create_fake_provider_user
    section = { "snippet" => "orders.each { |order| order.customer.name }", "question" => "Explain the consequence and a fix.", "concept" => "n_plus_one" }
    raw = { "status" => "keep", "demand" => { "status" => "matches", "artifact_quote" => "order.customer.name",
      "reason" => "The task requires following the association access to explain its repeated queries." } }
    allow(FakeService).to receive(:judge_verdict).and_return(raw)
    verdict = FakeService.new("fake-key").judge_section(user, ExerciseSection::CodeReview, section, rung: "mid_level", locked: false, assess_demand: true)
    expect(verdict.demand_judgment).to include("status" => "matches", "rung" => "mid_level")
    expect(ApiUsage.where(user: user, purpose: "judge_section").count).to eq(1)
  end
end
