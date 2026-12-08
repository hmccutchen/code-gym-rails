require "rails_helper"

RSpec.describe "Finding practice actions", type: :request do
  include FindingSourceFixtures

  let(:user) { create_user_with_key }
  let(:review) { finding_source_response(user) }
  let(:source) { FindingSource.for(review, "code_review") }

  before { login_as(user) }

  def submit(intent, row: nil, review: self.review, key: nil, **params)
    post response_finding_practice_path(review), params: {
      section_key: "code_review", finding_key: key || FindingSource.for(review, "code_review").finding_key,
      intent: intent, expected_state: FindingPractice.state_token(row)
    }.merge(params)
  end

  def schedule_earlier(days, owner: user)
    reviewed = finding_source_response(owner, date: days.days.ago.to_date)
    source = FindingSource.for(reviewed, "code_review")
    reviewed.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS),
      status: "scheduled", scheduled_at: days.hours.ago)
  end

  it "passes only the learner's permitted decision fields to the action" do
    expect(FindingPracticeAction).to receive(:new).with(user: user, response_id: review.id.to_s,
      input: { section_key: "code_review", finding_key: source.finding_key, intent: "schedule", expected_state: "unsaved" }).and_call_original
    submit("schedule", status: "resolved", return_to: "today")
    expect(review.finding_practices.sole.status).to eq("scheduled")
  end

  it "accepts once without changing the reviewed submission, mastery or current workload" do
    before_review = review.attributes
    before_exercise = review.daily_exercise.attributes
    expect { submit("schedule", return_to: "today") }.to change(FindingPractice, :count).by(1)
    expect(response).to redirect_to(root_path(anchor: "ai-review"))
    practice = review.finding_practices.sole
    first_acceptance = practice.scheduled_at
    expect(practice).to have_attributes(status: "scheduled", finding_key: source.finding_key)
    expect(first_acceptance).to be_present
    submit("schedule")
    expect(practice.reload.scheduled_at).to eq(first_acceptance)
    expect(review.reload.attributes).to eq(before_review)
    expect(review.daily_exercise.reload.attributes).to eq(before_exercise)
    expect(user.concept_masteries.count).to be_zero
  end

  it "dismisses, restores, defers and cancels without acting on stale tabs" do
    freeze_time do
      submit("dismiss", return_to: "history", page: 2)
      expect(response).to redirect_to(history_path(page: 2, anchor: "response-#{review.id}"))
      row = review.finding_practices.sole
      expect(row.status).to eq("dismissed")
      submit("schedule")
      expect(row.reload.status).to eq("dismissed")
      submit("schedule", row: row)
      old_token = FindingPractice.state_token(row.reload)
      old_acceptance = row.scheduled_at
      submit("defer", row: row)
      expect(row.reload.status).to eq("deferred")
      submit("schedule", row: row)
      expect(row.reload.scheduled_at).to be > old_acceptance
      submit("cancel", expected_state: old_token)
      expect(row.reload.status).to eq("scheduled")
      submit("cancel", row: row)
      expect(row.reload.status).to eq("cancelled")
      submit("schedule", row: row)
      expect(row.reload.status).to eq("scheduled")
    end
  end

  it "requires the exact currently scheduled replacement and preserves the other choices" do
    scheduled = (1..3).map { |day| schedule_earlier(day) }
    chosen = scheduled.first
    submit("schedule")
    expect(review.finding_practices).to be_empty
    submit("schedule", replace_id: chosen.id, replace_state: "stale")
    expect(user.finding_practices.scheduled).to match_array(scheduled)
    token = FindingPractice.state_token(chosen)
    submit("schedule", replace_id: chosen.id, replace_state: token)
    expect(chosen.reload.status).to eq("deferred")
    expect(user.finding_practices.scheduled).to match_array(scheduled.drop(1) + [ review.finding_practices.sole ])
    submit("schedule", replace_id: chosen.id, replace_state: token)
    expect(user.finding_practices.scheduled.count).to eq(3)
  end

  it "keeps another learner's source and scheduled replacement inaccessible" do
    other = create_user_with_key(email: "other-finding@example.com")
    foreign = schedule_earlier(1, owner: other)
    submit("cancel", review: foreign.source_response, row: foreign)
    expect(response).to have_http_status(:not_found)
    3.times { |n| schedule_earlier(n + 1) }
    submit("schedule", replace_id: foreign.id, replace_state: FindingPractice.state_token(foreign))
    expect(foreign.reload.status).to eq("scheduled")
    expect(review.finding_practices).to be_empty
  end

  it "can remove an invalidated scheduled source without permitting its reactivation" do
    submit("schedule")
    row = review.finding_practices.sole
    original = row.finding_key
    review.update_columns(ai_review: {})
    submit("cancel", row: row, key: original)
    expect(row.reload.status).to eq("cancelled")
    submit("schedule", row: row, key: original)
    expect(row.reload.status).to eq("cancelled")
  end

  it "keeps a committed resolution when an old scheduling or cancellation form is posted" do
    submit("schedule")
    row = review.finding_practices.sole
    earlier = FindingPractice.state_token(row)
    row.update!(status: "resolved")
    submit("cancel", expected_state: earlier)
    submit("schedule", row: row)
    expect(row.reload.status).to eq("resolved")
  end

  it "rejects forged or ineligible sources and accepts no evidence from the client" do
    submit("schedule", key: "forged")
    submit("schedule", expected_state: nil)
    submit("resolve", return_to: "https://example.invalid/")
    expect(response).to redirect_to(progress_path)
    expect(review.finding_practices).to be_empty
    original = source.finding_key
    review.update_columns(ai_review: {})
    submit("schedule", key: original, finding_text: source.finding_text)
    expect(review.finding_practices).to be_empty
  end
end
