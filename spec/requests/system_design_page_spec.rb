require "rails_helper"

RSpec.describe "A Guided System Design section on the page", type: :request do
  let(:user) { create_user_with_key }
  let(:section) do
    ProblemSetIngest.call({ "system_design" => FakeService::SystemDesign::GUIDED.deep_dup }, language: "ruby_rails",
      expected_keys: [ "system_design" ], daily: DailyKinds::DEFAULT, pitched_at: { "system_design" => "junior" },
      support_modes: { "system_design" => "guided" }).problem_set.fetch("system_design")
  end
  let(:best) { section.dig("answer_key", "parts", "part_1", "best") }
  let(:best_text) { ExerciseSection::SystemDesign::Parts.option_text(section["parts"].first, best) }

  before { login_as(user) }

  def reviewed_set
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "system_design" => section }, section_order: [ "system_design" ],
      plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
    DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
      answers: { "system_design" => StructuredAnswer.encode({ "part_1" => best, "synthesis" => "The server owns the cutoff." }, section) },
      section_ratings: { "system_design" => "right_level" },
      ai_review: { "system_design" => { "rating" => "solid", "correct" => "Clear parts" } })
  end

  it "shows each keyed option after review as the sample design's choice" do
    reviewed_set

    get root_path

    expect(response.body).to include("The sample design chose: #{CGI.escapeHTML(best_text)}")
    expect(response.body).not_to include("Best fit")
  end
end
