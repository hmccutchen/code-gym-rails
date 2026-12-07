require "rails_helper"

RSpec.describe "Read-only response readiness", type: :request do
  let(:user) { create_fake_provider_user }
  let!(:exercise) do
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current,
      problem_set: { "code_review" => FakeService::EXERCISE_PROBLEM_SET.fetch("code_review") }, section_order: %w[code_review])
  end
  let(:headers) { { "Content-Type" => "application/json", "Accept" => "application/json" } }
  let(:draft) { { answers: { code_review: "Move the query outside the loop." }, section_ratings: { code_review: "right_level" } } }
  let!(:saved) do
    exercise.create_daily_response!(user: user, date: exercise.date, answers: draft[:answers], section_ratings: draft[:section_ratings])
  end

  before { login_as(user) }

  def check(overrides = {})
    post "/responses/readiness", params: { response: draft.merge(draft_scope: exercise.draft_scope,
      manifest_revision: exercise.manifest_revision).merge(overrides) }.to_json, headers: headers
  end

  it "confirms the displayed draft without saving or enqueueing work" do
    before_attributes = saved.attributes
    expect { check }.not_to have_enqueued_job
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include("matches_draft" => true, "answered_sections" => [ "code_review" ],
      "submit_blocker" => nil, "submitted" => false,
      "draft_scope" => exercise.draft_scope, "manifest_revision" => 1, "draft_token" => saved.draft_token)
    expect(saved.reload.attributes).to eq(before_attributes)
  end

  it "does not confirm an old tab or overwrite the newer saved answer" do
    saved.update!(answers: { code_review: "A newer answer from another tab." })
    check
    expect(response.parsed_body.fetch("matches_draft")).to be(false)
    expect(saved.reload.answers.fetch("code_review")).to eq("A newer answer from another tab.")
  end

  it "does not confirm a blank visible form because the persisted draft is valid" do
    check(answers: { code_review: "" }, section_ratings: {})
    expect(response.parsed_body.fetch("matches_draft")).to be(false)
  end

  it "treats explicit null rating clears as absent persisted ratings" do
    saved.update!(section_ratings: {})
    check(section_ratings: { code_review: nil })
    expect(response.parsed_body).to include("matches_draft" => true, "submit_blocker" => "unrated")
  end

  it "does not create a response for a blank form" do
    saved.destroy!
    expect { check(answers: { code_review: "" }, section_ratings: {}) }.not_to change(DailyResponse, :count)
    expect(response.parsed_body).to include("matches_draft" => true, "submit_blocker" => "unanswered")
  end

  it "requires all active answer fields rather than confirming an old partial form" do
    check(answers: {})
    expect(response.parsed_body.fetch("matches_draft")).to be(false)
  end

  it "rejects an invalid rating instead of treating it as a clear" do
    saved.update!(section_ratings: {})
    check(section_ratings: { code_review: "bogus" })
    expect(response.parsed_body.fetch("matches_draft")).to be(false)
  end

  it "does not confirm malformed rating values dropped by strong parameters" do
    saved.update!(section_ratings: {})
    check(section_ratings: { code_review: [ "right_level" ] })
    expect(response.parsed_body.fetch("matches_draft")).to be(false)
  end

  it "refuses a stale scope without returning response state" do
    check(draft_scope: "#{exercise.draft_scope}-old")
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body).not_to have_key("answered_sections")
  end

  it "refuses an old manifest without returning response state" do
    check(manifest_revision: 0)
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body.fetch("status")).to eq("manifest_changed")
    expect(response.parsed_body).not_to have_key("answered_sections")
  end

  it "does not disclose another learner's draft" do
    other = create_fake_provider_user
    other_set = other.daily_exercises.create!(date: Date.current, generated_at: Time.current, problem_set: { "pattern" => {} })
    check(draft_scope: other_set.draft_scope)
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body).not_to have_key("answered_sections")
  end

  it "leaves addition status to the Add poll without recovering expired work" do
    addition = exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: "pattern", date: Date.current,
      draft_scope: exercise.draft_scope, status: "queued", created_at: 2.days.ago)
    check
    expect(response.parsed_body).not_to have_key("addition_pending")
    expect(addition.reload.status).to eq("queued")
  end

  it "reports submission without changing the submitted response" do
    saved.update!(submitted_at: Time.current)
    before_attributes = saved.attributes
    check
    expect(response.parsed_body.fetch("submitted")).to be(true)
    expect(saved.reload.attributes).to eq(before_attributes)
  end

  it "reads yesterday's open set after rollover, without moving it, until a newer set exists" do
    travel 1.day do
      check
      expect(response).to have_http_status(:ok)
      expect(exercise.reload.date).to eq(Date.current - 1)
    end
  end

  it "does not read yesterday's set after rollover once it was submitted on its day" do
    saved.update!(submitted_at: Time.current)
    travel 1.day do
      check
      expect(response).to have_http_status(:not_found)
    end
  end

  it "reads a held set without carrying its date forward" do
    user.update!(paused_generation_at: Time.current)
    travel 1.day do
      check
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.fetch("matches_draft")).to be(true)
      expect(exercise.reload.date).to eq(1.day.ago.to_date)
      expect(saved.reload.date).to eq(exercise.date)
    end
  end
end
