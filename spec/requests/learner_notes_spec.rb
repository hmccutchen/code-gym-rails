require "rails_helper"

RSpec.describe "Historical learner notes on Today", type: :request do
  let(:user) { create_user_with_key(email: "notes@example.com").tap { |owner| owner.update!(learner_notes_enabled: true) } }

  before { stub_env("LEARNER_NOTES" => "1") }

  def create_exercise_for(owner)
    DailyExercise.create!(
      user: owner, date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: {
        "code_review" => { "question" => "Find the bug", "snippet" => "def a; end", "concept" => "n_plus_one" },
        "pattern"     => { "title" => "Service Objects", "question" => "When?", "concept" => "service_objects" },
        "challenge"   => { "title" => "Build", "question" => "Implement X", "concept" => "other" }
      }
    )
  end

  def box = Nokogiri::HTML(response.body).at_css("#learner-note")

  it "keeps a stored note without showing it before submission" do
    exercise = create_exercise_for(user)
    saved_note = LearnerNote.create!(user: user, daily_exercise: exercise, body: "previously saved words", question_key: "hardest")
    login_as(user)

    get root_path

    expect(response).to have_http_status(:ok)
    expect(box).to be_nil
    expect(response.body).not_to include("previously saved words")
    expect(saved_note.reload.body).to eq("previously saved words")
  end

  it "shows the note read-only on the submitted day, under the question it was written to" do
    exercise = create_exercise_for(user)
    LearnerNote.create!(user: user, daily_exercise: exercise, body: "kept words", question_key: "duck_turns:code_review")
    DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, answers: { "code_review" => "answer" },
                          section_ratings: { "code_review" => "too_hard" }, submitted_at: Time.current)
    login_as(user)

    get root_path

    expect(box["data-controller"]).to be_nil
    expect(box.at_css("textarea")).to be_nil
    expect(box.text).to include("You asked the thinking partner about Code Review. What was unclear at first?", "kept words")
  end
end
