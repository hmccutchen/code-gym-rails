require "rails_helper"

RSpec.describe "Progress for Debugging concepts", type: :request do
  let(:user) { create_user_with_key }
  let(:concept) { ConceptVocabulary::DEBUGGING_CONCEPTS.first }

  before { login_as(user) }

  it "lists Debugging concepts" do
    get progress_path

    expect(response).to have_http_status(:ok)
    ConceptVocabulary::DEBUGGING_CONCEPTS.each { |name| expect(response.body).to include(name.humanize) }
  end

  it "lists them under the Debugging family heading" do
    get progress_path

    family = Nokogiri::HTML(response.body).css("section.progress-family").find { |section| section.at_css("> h2").text == I18n.t("section_families.debugging") }
    expect(family.css("a").map { |link| link["href"] }).to include(learn_concept_path(bucket: "debugging", concept: concept))
  end

  it "shows the rung an Independent Debugging attempt held" do
    exercise = DailyExercise.create!(user: user, date: 2.days.ago.to_date, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[debugging],
      problem_set: { "debugging" => { "question" => "q", "symptom" => "s", "concept" => concept, "pitched_at" => "senior", "support_mode" => "independent" } })
    DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
      answers: { "debugging" => "a" * 20 }, section_ratings: { "debugging" => "right_level" },
      concept_tags: { "debugging" => concept }, ai_review: { "debugging" => { "rating" => "solid", "correct" => "c" } })

    get progress_path

    expect(response.body).to include(concept.humanize)
    expect(RungLedger.for(user).held(concept, "debugging")).to eq("senior")
  end
end
