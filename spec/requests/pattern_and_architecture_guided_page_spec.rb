require "rails_helper"

RSpec.describe "A Guided Pattern or Architecture section on the page", type: :request do
  let(:user) { create_user_with_key }

  before { login_as(user) }

  def stored(kind, section)
    ProblemSetIngest.call({ kind => section.deep_dup }, language: "ruby_rails", expected_keys: [ kind ], daily: DailyKinds::DEFAULT,
      pitched_at: { kind => "junior" }, support_modes: { kind => "guided" }).problem_set.fetch(kind)
  end

  def todays_set(kind, section, answer: nil, submitted: false)
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { kind => section }, section_order: [ kind ], plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
    return exercise unless submitted

    DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
      answers: { kind => answer }, section_ratings: { kind => "right_level" },
      ai_review: { kind => { "rating" => "solid", "correct" => "Clear steps" } })
    exercise
  end

  describe "Pattern" do
    let(:raw) { FakeService::Pattern::GUIDED }
    let(:section) { stored("pattern", raw) }

    it "shows each step and its options before submission, never the key or the scaffold" do
      todays_set("pattern", section)

      get root_path

      expect(response.body).to include(CGI.escapeHTML(raw["parts"].first["prompt"]), CGI.escapeHTML(raw["parts"].first["best_option"]),
                                       'data-controller="guided-steps"', 'data-guided-steps-target="choice"')
      expect(response.body).not_to include(*raw["parts"].filter_map { |part| part["why"] }.map { |why| CGI.escapeHTML(why) })
      expect(response.body).not_to include("Where this logic lives today:", "The sample answer chose")
    end

    it "shows each keyed option after review as the sample's choice, with its reason" do
      best = section.dig("answer_key", "parts", "part_1", "best")
      todays_set("pattern", section, submitted: true,
        answer: StructuredAnswer.encode({ "part_1" => best, "synthesis" => "One service, a result object." }, section))

      get root_path

      expect(response.body).to include("You chose #{CGI.escapeHTML(raw["parts"].first["best_option"])}", "One service, a result object.",
        "The sample answer chose: #{CGI.escapeHTML(raw["parts"].first["best_option"])}", CGI.escapeHTML(raw["parts"].first["why"]))
      expect(response.body.scan("The sample answer chose:").size).to eq(2)
    end

    it "shows no sample choice and no reason after submission while the section has no review" do
      best = section.dig("answer_key", "parts", "part_1", "best")
      exercise = todays_set("pattern", section, submitted: true,
        answer: StructuredAnswer.encode({ "part_1" => best, "synthesis" => "One service, a result object." }, section))
      exercise.daily_response.update!(ai_review: {})

      get root_path

      expect(response.body).to include("One service, a result object.")
      expect(response.body).not_to include("The sample answer chose", *raw["parts"].filter_map { |part| part["why"] }.map { |why| CGI.escapeHTML(why) })
    end
  end

  describe "Architecture" do
    let(:raw) { FakeService::Architecture::GUIDED }
    let(:section) { stored("architecture", raw) }

    it "shows a written answer box for each step and the options it weighs, with no choice and no scaffold" do
      todays_set("architecture", section)

      get root_path

      expect(response.body).to include(*raw["parts"].map { |part| CGI.escapeHTML(part["prompt"]) }, CGI.escapeHTML(raw["options"].first),
                                       'data-guided-steps-target="written"')
      expect(response.body).not_to include('data-guided-steps-target="choice"', "Which option, and why:")
    end

    it "shows the written steps after review with no sample choice" do
      todays_set("architecture", section, submitted: true,
        answer: StructuredAnswer.encode({ "part_1" => "A job answers fast.", "synthesis" => "Move it to a job." }, section))

      get root_path

      expect(response.body).to include("A job answers fast.", "Move it to a job.")
      expect(response.body).not_to include("The sample answer chose")
    end
  end
end
