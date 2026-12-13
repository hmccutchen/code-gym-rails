require "rails_helper"

RSpec.describe "Help used before submitting", type: :request do
  let(:user) { create_user_with_key }
  let!(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[code_review pattern],
      problem_set: { "code_review" => { "concept" => "n_plus_one", "question" => "Find the bug", "snippet" => "def a; end" },
                     "pattern" => { "concept" => "memoization", "question" => "Explain the pattern." },
                     "challenge" => { "question" => "Not active." } })
  end
  let(:answers) { { code_review: "Preload the authors.", pattern: "" } }

  before { login_as(user) }

  def save(aids: nil, submit: false, **fields)
    body = { answers: answers, section_ratings: { code_review: "right_level" },
             draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision, **fields }
    body[:aids] = aids if aids
    body[:submit] = "1" if submit
    post responses_path, params: { response: body }, as: :json
  end

  def stored = user.daily_responses.find_by!(daily_exercise: exercise).section_aids

  def append_duck_turn(section, version)
    DuckThread.append!(exercise, section, message: "stuck", answer: "What runs first?",
                       expected_version: version, expected_scope: exercise.draft_scope)
  end

  it "merges the aids an autosave carries and keeps them when a later save leaves them out" do
    save(aids: { code_review: %w[hint] })
    save(aids: { code_review: %w[reference] })
    save

    expect(response).to have_http_status(:ok)
    expect(stored).to eq("sections" => { "code_review" => { "hint" => true, "reference" => true } })
  end

  it "ignores aids for an inactive or unknown section, unknown tokens and a posted Duck value" do
    save(aids: { challenge: %w[hint], pattern: %w[duck duck_turns], bogus: %w[hint], code_review: "hint" })

    expect(response).to have_http_status(:ok)
    expect(stored).to eq({})
  end

  it "writes nothing for a stale draft scope" do
    save(aids: { code_review: %w[hint] }, draft_scope: "#{exercise.draft_scope}-old")

    expect(response).to have_http_status(:conflict)
    expect(user.daily_responses.find_by(daily_exercise: exercise)).to be_nil
  end

  it "records the aids, the Duck counts and the record flag at submit" do
    append_duck_turn("code_review", 0)
    append_duck_turn("code_review", 1)
    save(aids: { code_review: %w[hint] })
    save(aids: { code_review: %w[reference] }, submit: true)

    expect(response).to have_http_status(:ok)
    expect(stored).to eq("sections" => { "code_review" => { "hint" => true, "reference" => true,
                                                            "duck_turns" => 2, "duck_cleared" => 0 } },
                         "recorded" => true)
  end

  it "marks a submit that used no help as recorded" do
    save(submit: true)

    expect(stored).to eq("sections" => {}, "recorded" => true)
  end

  it "stores no aids when the submit is blocked" do
    save(aids: { code_review: %w[hint] }, section_ratings: {}, submit: true)

    expect(response).to have_http_status(:unprocessable_content)
    expect(user.daily_responses.find_by(daily_exercise: exercise)&.section_aids.to_h).to eq({})
  end

  it "leaves the record unchanged on a repeated submit and on a stale autosave after submit" do
    save(aids: { code_review: %w[hint] }, submit: true)
    recorded = stored
    expect(append_duck_turn("pattern", 0)).to eq(:submitted)

    save(aids: { code_review: %w[reference], pattern: %w[hint] }, submit: true)
    expect(response).to have_http_status(:ok)
    save(aids: { pattern: %w[reference] })
    expect(response.parsed_body["submitted"]).to be(true)

    expect(stored).to eq(recorded)
  end

  it "writes nothing on a readiness check that carries aids" do
    save
    before_attributes = user.daily_responses.find_by!(daily_exercise: exercise).attributes

    post "/responses/readiness", params: { response: { answers: answers, section_ratings: { code_review: "right_level" },
      aids: { code_review: %w[hint reference] }, draft_scope: exercise.draft_scope,
      manifest_revision: exercise.manifest_revision } }, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include("matches_draft" => true)
    expect(user.daily_responses.find_by!(daily_exercise: exercise).attributes).to eq(before_attributes)
  end
end
