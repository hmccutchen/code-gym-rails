require "rails_helper"

RSpec.describe "History for a Debugging section", type: :request do
  let(:user) { create_user_with_key }
  let(:independent_case) { FakeService::Debugging::DUPLICATE_CHARGE.deep_dup.merge("pitched_at" => "mid_level", "support_mode" => "independent") }
  let(:guided_case) { FakeService::Debugging::GUIDED.deep_dup.merge("pitched_at" => "junior", "support_mode" => "guided") }
  let(:case_data) { independent_case }
  let(:key) { case_data["answer_key"] }
  let(:stages) { key["stages"] }
  let(:private_text) { [ *key["causes"], *key["causal_chain"], *key["alternatives"], *key["discriminating_observations"] ] }

  before { login_as(user) }

  def escaped(text) = CGI.escapeHTML(text)

  def store_day(reviewed:, frozen: 1)
    exercise = DailyExercise.create!(user: user, date: 2.days.ago.to_date, generated_at: Time.current, language: "ruby_rails",
                                     section_order: %w[debugging], problem_set: { "debugging" => case_data })
    DailyResponse.create!(
      user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
      answers: { "debugging" => "" }, section_ratings: { "debugging" => "right_level" },
      concept_tags: { "debugging" => case_data["concept"] },
      debugging_stages: { "debugging" => Array.new(frozen) { |index| { "answer" => "Frozen answer #{index + 1}", "frozen_at" => Time.current.iso8601 } } },
      ai_review: reviewed ? { "debugging" => { "rating" => "solid", "correct" => "Found the retry" } } : nil
    )
  end

  shared_examples "an unreviewed Debugging day" do
    before { store_day(reviewed: false) and get history_path }

    it "shows the symptom, the frozen answer and the stages never reached" do
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(escaped(case_data["symptom"]), "Frozen answer 1", "Stage 3 of 3")
      expect(response.body.scan("Not reached before submitting.").size).to eq(2)
    end

    it "shows no answer key text and no later-stage evidence" do
      expect(response.body).not_to include("What was really going on")
      private_text.each { |text| expect(response.body).not_to include(escaped(text)) }
      stages.each { |stage| expect(response.body).not_to include(escaped(stage["evidence"])) }
    end
  end

  shared_examples "a reviewed Debugging day" do
    before { store_day(reviewed: true, frozen: 3) and get history_path }

    it "shows the answer key and every stage's evidence" do
      expect(response.body).to include("What was really going on", "Found the retry")
      private_text.each { |text| expect(response.body).to include(escaped(text)) }
      stages.each { |stage| expect(response.body).to include(escaped(stage["evidence"])) }
      expect(response.body).not_to include("Not reached before submitting.")
    end
  end

  describe "Independent" do
    it_behaves_like "an unreviewed Debugging day"
    it_behaves_like "a reviewed Debugging day"
  end

  describe "Guided" do
    let(:case_data) { guided_case }
    let(:later_hints) { stages.map { |stage| stage["hint"] } }

    it_behaves_like "an unreviewed Debugging day"

    it "shows no hint of a stage that was never reached" do
      store_day(reviewed: false)
      get history_path

      later_hints.each { |hint| expect(response.body).not_to include(escaped(hint)) }
    end

    it_behaves_like "a reviewed Debugging day"
  end
end
