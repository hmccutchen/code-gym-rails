require "rails_helper"

RSpec.describe FakeService, "immediate finding applications" do
  include FindingSourceFixtures

  let(:owner) { User.create!(email: "fake-immediate@example.com", provider: "fake", api_keys: { "fake" => "fake-test-key" }, skill_level: "mid_level") }
  let(:service) { AiService.for(owner) }
  let(:kind) { ExerciseSection::CodeReview }

  sample_kind = ->(sample) { ExerciseSection.find(FindingCriterion.find(sample.fetch(:criterion), version: FindingCriterion::VERSION).kind) }
  immediate_samples = FindingSourceFixtures::SAMPLES.select { |_sample_key, sample| sample_kind.(sample).immediate_finding? }

  it "still has samples to run once kinds with no immediate attempt are left out" do
    expect(immediate_samples).to be_present
  end

  immediate_samples.each do |sample_key, sample|
    it "delivers a fresh judged application of #{sample.fetch(:criterion)} through the local fake" do
      criterion = FindingCriterion.find(sample.fetch(:criterion), version: FindingCriterion::VERSION)
      response = finding_source_response(owner, kind: criterion.kind, sample_key: sample_key)
      source = FindingSource.for(response, criterion.kind)
      result = service.generate_judged_exercise(owner, language: "ruby_rails", finding_source: source, immediate: true)
      section = result.problem_set.fetch(criterion.kind)
      target = result.finding_target
      expect(target).to include("criterion" => criterion.id, "artifact_digest" => FindingCriterion.digest(section))
      expect(FindingCriterion.anchored?(section, criterion, target.fetch("artifact_quote"))).to be(true)
      expect(section.fetch(criterion.artifact_field)).not_to eq(response.section_data(criterion.kind).fetch(criterion.artifact_field))
      expect(owner.api_usages.order(:id).pluck(:purpose, :provider)).to eq([ %w[generate_exercise fake], %w[judge_section fake] ])
    end
  end

  it "rejects an unrecognized new task even if its prior artifact describes a supported finding" do
    unrelated = { "question" => "Return the account's label.", "snippet" => "account.label", "concept" => "n_plus_one" }
    verdict = service.judge_section(owner, kind, unrelated, rung: "mid_level", locked: false,
      prior_finding_artifact: "line_items.sum { |item| item.vendor.charges.count }", immediate: true)
    expect(verdict).to be_reject
  end
end
