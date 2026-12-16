require "rails_helper"

RSpec.describe "A Guided Code Review section on the page", type: :request do
  let(:user) { create_user_with_key }
  let(:raw) { FakeService::CodeReview::GUIDED }
  let(:section) do
    ProblemSetIngest.call({ "code_review" => raw.deep_dup }, language: "ruby_rails", expected_keys: [ "code_review" ], daily: DailyKinds::DEFAULT,
      pitched_at: { "code_review" => "junior" }, support_modes: { "code_review" => "guided" }).problem_set.fetch("code_review")
  end

  before { login_as(user) }

  it "shows the snippet and each step before submission, never the planted key or a step's reason" do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "code_review" => section }, section_order: [ "code_review" ],
      plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })

    get root_path

    expect(response.body).to include(*raw["parts"].map { |part| CGI.escapeHTML(part["prompt"]) }, 'data-guided-steps-target="written"',
                                     'data-guided-steps-target="choice"', "loyalty_tier")
    hidden = [ *raw["answer_key"].values, *raw["parts"].filter_map { |part| part["why"] } ]
    expect(response.body).not_to include(*hidden.map { |text| CGI.escapeHTML(text) })
  end
end
