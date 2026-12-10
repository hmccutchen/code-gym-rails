require "rails_helper"

RSpec.describe "Pages that meet a stored System Design or Debugging section", type: :request do
  let(:user) { create_user_with_key }
  let(:design_concept) { ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS.first }
  let(:debugging_concept) { ConceptVocabulary::DEBUGGING_CONCEPTS.first }

  before { login_as(user) }

  def sections
    {
      "system_design" => { "title" => "Lunch orders", "scenario" => "About 40 people order lunch.",
                           "question" => "Design the order board.", "concept" => design_concept,
                           "pitched_at" => "junior", "support_mode" => "guided",
                           "parts" => [ { "id" => "boundaries", "prompt" => "Which parts stay apart?" } ],
                           "answer_key" => { "reference" => "SENTINEL-DESIGN-KEY" } },
      "debugging" => { "title" => "Duplicate charge", "scenario" => "A customer was charged twice.",
                       "question" => "What could cause it, and what would you check first?", "concept" => debugging_concept,
                       "pitched_at" => "mid_level", "support_mode" => "independent",
                       "answer_key" => { "stages" => [ { "evidence" => "SENTINEL-STAGE-TWO" } ] } }
    }
  end

  def stored_set(date:, submitted:)
    exercise = DailyExercise.create!(user: user, date: date, generated_at: Time.current, problem_set: sections,
                                     section_order: %w[system_design debugging],
                                     plan_notes: { "daily_kinds" => %w[code_review design_comparison] })
    DailyResponse.create!(
      user: user, daily_exercise: exercise, date: date, submitted_at: (Time.current if submitted),
      answers: { "system_design" => "parts:{\"boundaries\":\"Orders and menus apart.\"}", "debugging" => "Retry of the job." },
      section_ratings: { "system_design" => "right_level", "debugging" => "right_level" },
      concept_tags: submitted ? { "system_design" => design_concept, "debugging" => debugging_concept } : {},
      debugging_stages: { "debugging" => [ { "answer" => "Retry of the job.", "frozen_at" => Time.current.iso8601 } ] },
      ai_review: submitted ? { "system_design" => { "rating" => "solid", "correct" => "Clear parts" },
                             "debugging" => { "rating" => "developing", "correct" => "Good first check" } } : nil
    )
  end

  it "renders today's unsubmitted set with both sections and no answer key" do
    stored_set(date: Date.current, submitted: false)

    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Design from requirements", "Symptom-first debugging", "Design the order board.")
    expect(response.body).not_to include("SENTINEL")
  end

  it "renders the submitted set with its review" do
    stored_set(date: Date.current, submitted: true)

    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Clear parts", "Good first check")
  end

  it "renders History with the stored day" do
    stored_set(date: 2.days.ago.to_date, submitted: true)

    get history_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Design from requirements")
  end

  it "keeps Learn and Progress free of the dormant Debugging bucket, and lists System Design's once it is offered" do
    stored_set(date: 2.days.ago.to_date, submitted: true)

    get learn_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(design_concept.humanize)
    expect(response.body).not_to include(debugging_concept.humanize)

    get progress_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(design_concept.humanize)
    expect(response.body).not_to include(debugging_concept.humanize)
  end
end
