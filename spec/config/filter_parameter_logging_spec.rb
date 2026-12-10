require "rails_helper"

RSpec.describe "Request log parameter filtering" do
  let(:filter) { ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters) }

  def outcome(params) = filter.filter(params)

  it "filters the login code" do
    expect(outcome("code" => "123456")).to eq("code" => "[FILTERED]")
  end

  # Entries match as substrings, so a bare :code would also hide these keys.
  it "matches the login code exactly, not every key that contains it" do
    expect(outcome("section" => "code_review", "code_review_mode" => "x"))
      .to eq("section" => "code_review", "code_review_mode" => "x")
  end

  it "filters what an engineer writes" do
    params = {
      "response" => { "answers" => { "code_review" => "my answer" } },
      "message" => "a duck message", "question" => "a follow-up",
      "pseudocode" => "a plan", "prior_alternates" => [ "an earlier framing" ],
      "thread" => [ { "role" => "user", "content" => "an earlier turn" } ]
    }

    expect(outcome(params).to_s).not_to include("my answer", "a duck message", "a follow-up", "a plan",
                                                "an earlier framing", "an earlier turn")
  end

  it "filters the immediate practice answer while preserving answer metadata" do
    expect(outcome("answer" => "my reasoning", "answered_at" => "today"))
      .to eq("answer" => "[FILTERED]", "answered_at" => "today")
  end

  it "filters review claims and objections from parameters and SQL bind values" do
    fields = { "graded_claim" => "a claim quoting the learner", "body" => "a learner's objection", "missed_index" => "0" }
    filtered = { "graded_claim" => "[FILTERED]", "body" => "[FILTERED]", "missed_index" => "0" }
    expect(outcome("review_objection" => fields)).to eq("review_objection" => filtered)
    expect(ActiveRecord::Base.inspection_filter.filter(fields).transform_values(&:to_s)).to eq(filtered)
  end

  it "filters stored immediate practice content in SQL bind values" do
    fields = { "artifact" => "task", "target" => "criterion", "result" => "learner quote", "answer" => "my answer" }
    expect(ActiveRecord::Base.inspection_filter.filter(fields).transform_values(&:to_s)).to eq(fields.transform_values { "[FILTERED]" })
  end

  it "filters a learner note and an explanation, matched exactly so plan_notes and notes stay readable" do
    expect(outcome("learner_note" => "stuck", "explanation" => "mine", "body" => "text"))
      .to eq("learner_note" => "[FILTERED]", "explanation" => "[FILTERED]", "body" => "[FILTERED]")
    expect(outcome("plan_notes" => "x", "learner_notes" => "y", "explanation_section" => "z"))
      .to eq("plan_notes" => "x", "learner_notes" => "y", "explanation_section" => "z")
  end

  it "filters a person's name" do
    expect(outcome("user" => { "name" => "Ada" })).to eq("user" => { "name" => "[FILTERED]" })
  end

  it "matches a name exactly, not every key that contains it" do
    expect(outcome("filename" => "plan.rb")).to eq("filename" => "plan.rb")
  end

  it "keeps mastery receipts and correction suffixes out of parameters and record inspection" do
    fields = { "mastery_application" => { "version" => 1 }, "review_reconciliation" => { "version" => 1 } }
    expect(outcome(fields)).to eq(fields.transform_values { "[FILTERED]" })
    expect(DailyResponse.new(mastery_application: fields["mastery_application"]).inspect).to include("mastery_application: [FILTERED]")
    expect(ConceptMastery.new(review_reconciliation: fields["review_reconciliation"]).inspect).to include("review_reconciliation: [FILTERED]")
  end

  it "keeps a Debugging section's frozen stage answers out of parameters and record inspection" do
    stages = { "debugging" => [ { "answer" => "my first check", "frozen_at" => "today" } ] }

    expect(outcome("debugging_stages" => stages)).to eq("debugging_stages" => "[FILTERED]")
    expect(ActiveRecord::Base.inspection_filter.filter("debugging_stages" => stages)).to eq("debugging_stages" => "[FILTERED]")
    expect(DailyResponse.new(debugging_stages: stages).inspect).to include("debugging_stages: [FILTERED]")
  end

  it "filters a browser install's push keys but keeps its endpoint" do
    expect(outcome("p256dh" => "k", "auth" => "a", "endpoint" => "https://fcm.googleapis.com/x"))
      .to eq("p256dh" => "[FILTERED]", "auth" => "[FILTERED]", "endpoint" => "https://fcm.googleapis.com/x")
  end
end
