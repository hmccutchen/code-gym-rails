require "rails_helper"

RSpec.describe "Optional demand evidence through the existing judge" do
  include AuthHelpers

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
