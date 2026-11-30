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
end
