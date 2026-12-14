require "rails_helper"

RSpec.describe "Optional demand evidence through the existing judge" do
  include AuthHelpers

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
