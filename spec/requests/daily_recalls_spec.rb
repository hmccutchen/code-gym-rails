require "rails_helper"

RSpec.describe "Daily recall requests", type: :request do
  let(:user) { create_fake_provider_user }
  before { login_as(user) }

  it "returns an omitted offer without a generated exercise or provider call" do
    expect(AiService).not_to receive(:for)
    expect { post offer_daily_recall_path, params: { draft_scope: "missing" }, as: :json }.not_to change(DailyRecall, :count)
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("status" => "omitted")
  end

  it "maps a completed outcome without adding an answer key" do
    payload = { status: "uncertain", result: nil, explanation: "A short correction." }
    allow(DailyRecallSession).to receive(:complete).and_return(DailyRecallSession::Outcome.new(status: :completed, payload: payload))
    post daily_recall_path, params: { id: 1, date: Date.current.iso8601, status: "uncertain" }, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq(payload.stringify_keys)
  end

  { stale: :conflict, not_found: :not_found, invalid: :unprocessable_content }.each do |outcome, http_status|
    it "maps #{outcome} to #{http_status}" do
      allow(DailyRecallSession).to receive(:complete).and_return(DailyRecallSession::Outcome.new(status: outcome, payload: {}))
      post daily_recall_path, params: { id: 1, date: Date.current.iso8601, status: "answered", choice_id: "a" }, as: :json
      expect(response).to have_http_status(http_status)
      expect(response.parsed_body).to include("error" => a_kind_of(String))
      expect(response.parsed_body).not_to have_key("explanation")
    end
  end

  it "raises for an unmapped outcome" do
    allow(DailyRecallSession).to receive(:offer).and_return(DailyRecallSession::Outcome.new(status: :unknown, payload: {}))
    expect { post offer_daily_recall_path, params: { draft_scope: "missing" }, as: :json }.to raise_error(ArgumentError, /Unhandled recall outcome/)
  end

  it "requires authentication" do
    delete logout_path
    post offer_daily_recall_path, params: { draft_scope: "missing" }, as: :json
    expect(response).to redirect_to(login_path)
  end

  it "enforces CSRF before any selection", :with_csrf do
    expect(DailyRecallSession).not_to receive(:offer)
    post offer_daily_recall_path, params: { draft_scope: "missing" }, as: :json
    expect(response).to redirect_to(login_path)
  end

  describe "a prepared dynamic question" do
    let(:exercise) do
      user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current,
        section_order: %w[architecture], problem_set: { "architecture" => { "concept" => "build_vs_buy", "question" => "Build or buy a parser?" } })
    end
    let(:question_payload) do
      {
        "schema_version" => 1, "purpose" => "retention", "concept" => "open_closed", "bucket" => "ruby_rails",
        "stem" => "Which change lets a formatter support a new data format without editing its dispatch logic?",
        "choices" => [ { "id" => "b", "text" => "Add another conditional." }, { "id" => "a", "text" => "Register a formatter." },
          { "id" => "c", "text" => "Duplicate the dispatcher." } ],
        "correct_choice_id" => "a", "explanation" => "A formatter registry lets new formatters extend the dispatcher through the same interface."
      }
    end

    def prepare_recall(**attributes)
      user.daily_recalls.create!({ daily_exercise: exercise, date: exercise.date, source: "dynamic", status: "ready",
        question_id: SecureRandom.uuid, question_version: 1, question_payload: question_payload, selected_at: Time.current,
        draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision }.merge(attributes))
    end

    def offer_recall
      post offer_daily_recall_path, params: { draft_scope: exercise.reload.draft_scope }, as: :json
    end

    def complete_recall(recall, **attributes)
      post daily_recall_path, params: { id: recall.id, date: recall.date.iso8601, status: "answered", choice_id: "a", **attributes }, as: :json
    end

    it "serves only the saved public text and scores against that exact question" do
      recall = prepare_recall
      expect(AiService).not_to receive(:for)

      complete_recall(recall)
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).not_to have_key("explanation")

      offer_recall
      expect(response).to have_http_status(:ok)
      expected = { "status" => "offered", "recall" => { "id" => recall.id, "date" => recall.date.iso8601,
        "question" => { "id" => recall.question_id, "version" => 1, "stem" => question_payload.fetch("stem"), "choices" => question_payload.fetch("choices") } } }
      expect(response.parsed_body).to eq(expected)
      expect(recall.reload.exposed_at).to be_present
      expect { offer_recall }.not_to change { recall.reload.exposed_at }
      expect(response.parsed_body).to eq(expected)

      complete_recall(recall)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("status" => "answered", "result" => "correct", "explanation" => question_payload.fetch("explanation"))
      expect(recall.reload).to have_attributes(status: "answered", selected_choice: "a", result: "correct")
    end

    it "keeps pending preparation private and refuses completion before an offer" do
      recall = prepare_recall(status: "pending", selected_at: nil, question_payload: nil)

      offer_recall
      expect(response.parsed_body).to eq("status" => "omitted")
      complete_recall(recall)
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).not_to have_key("explanation")
      expect(recall.reload).to have_attributes(status: "pending", exposed_at: nil, completed_at: nil)
    end

    it "keeps unavailable preparation private" do
      recall = prepare_recall(status: "unavailable", selected_at: nil, question_payload: nil, completed_at: Time.current)

      offer_recall
      expect(response.parsed_body).to eq("status" => "omitted")
      expect(recall.reload.exposed_at).to be_nil
    end

    it "suppresses an unexposed question after the manifest changes" do
      recall = prepare_recall
      exercise.update!(section_order: %w[architecture pattern], problem_set: exercise.problem_set.merge("pattern" => { "concept" => "strategy" }))

      offer_recall
      expect(response.parsed_body).to eq("status" => "omitted")
      expect(recall.reload).to have_attributes(status: "unavailable", exposed_at: nil)
    end

    it "invalidates an open offer without grading after the draft scope changes" do
      recall = prepare_recall
      offer_recall
      expect(recall.reload.status).to eq("offered")
      exercise.update!(generated_at: 1.minute.from_now)

      complete_recall(recall)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("status" => "invalidated", "result" => nil)
      expect(recall.reload).to have_attributes(status: "invalidated", selected_choice: nil, result: nil)
    end

    it "preserves the first answer and withholds feedback after the draft scope changes" do
      recall = prepare_recall
      offer_recall
      complete_recall(recall)
      expect(recall.reload.status).to eq("answered")
      exercise.update!(generated_at: 1.minute.from_now)

      expect { complete_recall(recall, status: "uncertain", choice_id: nil) }.not_to change { recall.reload.attributes }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("status" => "answered", "result" => "correct")
    end

    it "omits malformed data without exposing the question" do
      recall = prepare_recall
      DailyRecall.where(id: recall.id).update_all(question_payload: question_payload.merge("schema_version" => 999))

      offer_recall
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("status" => "omitted")
      expect(recall.reload).to have_attributes(status: "unavailable", exposed_at: nil)
    end
  end
  describe "a question the recall job wrote" do
    include FindingSourceFixtures

    let(:exercise) do
      user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current, section_order: %w[architecture],
        problem_set: { "architecture" => { "concept" => "build_vs_buy", "question" => "Build or buy a parser?" } })
    end
    let(:practice) do
      response = finding_source_response(user, date: Date.yesterday)
      response.update!(submitted_at: Date.yesterday.in_time_zone.noon)
      source = FindingSource.for(response, "code_review")
      response.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "scheduled", scheduled_at: Time.current)
    end

    before do
      stub_env("DYNAMIC_RECALL" => "1")
      practice
      PrepareDailyRecallJob.perform_now(user_id: user.id, exercise_id: exercise.id)
    end

    it "offers it, grades the answer and returns the explanation only after it" do
      recall = user.daily_recalls.sole
      post offer_daily_recall_path, params: { draft_scope: exercise.draft_scope }, as: :json
      expect(response.parsed_body.dig("recall", "question", "stem")).to eq(FakeService::Recall::QUESTION.fetch("stem"))
      expect(response.body).not_to include("correct_choice_id", FakeService::Recall::QUESTION.fetch("explanation"))

      post daily_recall_path, params: { id: recall.id, date: recall.date.iso8601, status: "answered",
        choice_id: recall.question.correct_choice_id }, as: :json
      expect(response.parsed_body).to eq("status" => "answered", "result" => "correct",
        "explanation" => FakeService::Recall::QUESTION.fetch("explanation"))
    end

    it "withdraws it at offer time once the learner objects to the finding behind it" do
      contest_missed_claim(practice.source_response)

      post offer_daily_recall_path, params: { draft_scope: exercise.draft_scope }, as: :json
      expect(response.parsed_body).to eq("status" => "omitted")
      expect(user.daily_recalls.sole).to have_attributes(status: "unavailable", exposed_at: nil)
    end
  end
end
