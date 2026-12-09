require "rails_helper"

RSpec.describe "Finding-specific generation" do
  include FindingSourceFixtures

  let(:user) { User.create!(email: "finding-generation@example.com", skill_level: "mid_level") }
  let(:response) { finding_source_response(user, date: 1.day.ago.to_date) }
  let(:source) { FindingSource.for(response, "code_review") }
  let(:service) { FakeService.new("fake") }
  let(:requests) { [] }
  let(:plan) { plan_for(size: DaySize.initial, waiting_checks: [], selected_kinds: [ ExerciseSection::CodeReview ], code_review_mode: :application_code, code_review_files: :single) }
  let(:artifact) { "line_items.sum { |item| item.vendor.charges.count }" }
  let(:quote) { "item.vendor.charges.count" }
  let(:judgments) { [ { "status" => "keep", "criterion" => source.criterion, "artifact_quote" => quote } ] }
  let(:draft) do
    { "code_review" => { "snippet" => artifact, "question" => "Explain the query growth as this report gains items.",
      "concept" => "n_plus_one", "scenario" => "A supplier charges report." } }
  end

  before do
    allow(service).to receive(:fresh_service).and_return(service)
    allow(DailyPlan).to receive(:for).and_return(plan)
    allow(service).to receive(:call) do |request|
      requests << request
      reply = case request.purpose
      when "generate_exercise", "retry_section" then draft
      when "judge_section" then judgments.shift
      else raise "Unexpected provider purpose"
      end
      { text: reply.to_json, input_tokens: 0, output_tokens: 0, model: "fake", cache_read_tokens: 0, cache_write_tokens: 0 }
    end
  end

  it "uses ordinary generation and blind judging and binds the final ingested artifact" do
    user.update!(focus_areas: %w[testing])
    result = service.generate_judged_exercise(user, language: "ruby_rails", finding_source: source)
    expect(requests.map(&:purpose)).to eq(%w[generate_exercise judge_section])
    generated, judged = requests
    expect(requests.map(&:prompt).join).not_to include("Optional scenario theme:", "Priority focus areas: testing")
    expect(generated.prompt).to include(FindingCriterion.find(source.criterion, version: source.criterion_version).description)
    expect(judged.sensitive?).to be(true)
    expect(judged.prompt).to include(artifact, source.artifact_quote)
    expect([ generated.prompt, judged.prompt ].join).not_to include(source.answer_quote, source.finding_text, source.finding_key)
    section = result.problem_set.fetch("code_review")
    expect(section["pitched_at"]).to eq("mid_level")
    expect(result.finding_target).to include("source_response_id" => response.id, "artifact_quote" => quote,
      "artifact_digest" => FindingCriterion.digest(section))
  end

  it "judges a locked exercise using its exact kind-specific difficulty" do
    user.update!(section_kind_levels: { "code_review" => "senior" }, locked_section_kinds: [ "code_review" ])
    result = service.generate_judged_exercise(user, language: "ruby_rails", finding_source: source)
    section = result.problem_set.fetch("code_review")
    judge = requests.find { |request| request.purpose == "judge_section" }
    definition = ExerciseSection::CodeReview.difficulty_definition(rung: "senior", section: section)
    expect(judge.system).to include("Pitched at: senior (locked: this level was asked for unconditionally)", "Level meaning: #{definition}")
  end

  context "when the first judged task tests a different mechanism" do
    let(:judgments) do
      [ { "status" => "keep", "criterion" => "committing_partial_writes", "artifact_quote" => quote },
        { "status" => "keep", "criterion" => source.criterion, "artifact_quote" => quote } ]
    end

    it "carries the requested criterion through the bounded retry and checks the replacement" do
      result = service.generate_judged_exercise(user, language: "ruby_rails", finding_source: source)
      expect(requests.map(&:purpose)).to eq(%w[generate_exercise judge_section retry_section judge_section])
      expect(requests[2].prompt).to include(FindingCriterion.find(source.criterion, version: source.criterion_version).description)
      expect(result.finding_target.fetch("artifact_digest")).to eq(FindingCriterion.digest(result.problem_set.fetch("code_review")))
    end
  end

  it "fails before dispatch when another learner owns the finding" do
    another = User.create!(email: "unrelated-generation@example.com")
    expect { service.generate_judged_exercise(another, finding_source: source) }.to raise_error(ArgumentError, /eligible/)
    expect(requests).to be_empty
  end

  context "when the selection does not host the source criterion" do
    let(:plan) { plan_for(size: DaySize.initial, waiting_checks: [], selected_kinds: [ ExerciseSection::Pattern ]) }

    it "leaves the plan in place and avoids a billed request" do
      expect { service.generate_judged_exercise(user, finding_source: source) }.to raise_error(ArgumentError, /cannot host/)
      expect(requests).to be_empty
    end
  end
end
