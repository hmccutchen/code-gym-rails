require "rails_helper"

RSpec.describe FindingPracticeAttempt, type: :model do
  include FindingSourceFixtures

  let(:user) { create_user_with_key }
  let(:practice) { finding_for(user) }
  let(:artifact) { { "snippet" => "private exercise text" } }
  let(:target) { { "finding_key" => "private target key" } }
  let(:result) { { "outcome" => "addressed", "feedback" => "private feedback" } }
  let(:attempt) do
    described_class.create!(finding_practice: practice, language: "ruby_rails", status: "generating", claimed_at: Time.current)
  end

  def finding_for(owner)
    response = finding_source_response(owner)
    source = FindingSource.for(response, "code_review")
    response.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "available")
  end

  it "has one durable attempt per finding, owned through the original response" do
    persisted = attempt
    expect(user.finding_practice_attempts.sole).to eq(persisted)
    expect(practice.reload.finding_practice_attempt).to eq(attempt)
    duplicate = attempt.attributes.except("id")
    expect { described_class.transaction(requires_new: true) { described_class.insert_all!([ duplicate ]) } }
      .to raise_error(ActiveRecord::RecordNotUnique)
    expect(attempt.update(language: "javascript")).to be(false)
    expect(attempt.update(finding_practice: finding_for(create_user_with_key(email: "other-attempt@example.com")))).to be(false)
  end

  it "publishes the judged artifact and target together and freezes the answer and result" do
    expect(attempt.update(status: "ready", claimed_at: nil, artifact: artifact)).to be(false)
    attempt.reload.update!(status: "ready", claimed_at: nil, artifact: artifact, target: target)
    attempt.artifact["snippet"] = "overwritten"
    expect(attempt.save).to be(false)
    expect(attempt.reload.update(target: nil)).to be(false)
    attempt.reload.update!(status: "grading", answer: "private learner answer", claimed_at: Time.current)
    expect(attempt.update(answer: "different answer")).to be(false)
    attempt.reload.update!(status: "grading_failed", claimed_at: nil)
    attempt.update!(status: "grading", claimed_at: Time.current)
    attempt.update!(status: "completed", result: result, claimed_at: nil)
    expect(attempt.update(result: result.merge("feedback" => "later"))).to be(false)
    expect(attempt.reload.inspect).not_to include("private exercise text", "private target key", "private learner answer", "private feedback")
  end

  it "rejects invalid claim, answer and result shapes" do
    expect(attempt.update(status: "ready", artifact: artifact, target: target)).to be(false)
    expect(attempt.reload.update(status: "generation_failed", claimed_at: nil)).to be(true)
    expect(attempt.update(status: "ready", artifact: [], target: target)).to be(false)
    attempt.reload.update!(status: "ready", artifact: artifact, target: target)
    [ "", " ", "a" * (described_class::MAX_ANSWER_LENGTH + 1) ].each do |answer|
      expect(attempt.update(status: "grading", answer: answer, claimed_at: Time.current)).to be(false)
    end
    expect(attempt.reload.update(status: "completed", result: result)).to be(false)
  end

  it "reserves only the draft and its judgment when the plan allows no retry", :aggregate_failures do
    stub_const("ImmediateFindingPlan::JUDGE_RETRIES", 0)
    plan = ImmediateFindingPlan.for(user, practice.current_source, language: "ruby_rails")
    first_pass = CallProfiles.worst_case_seconds_for("generate_exercise") + CallProfiles.worst_case_seconds_for("judge_section")

    expect(plan.judge_retries(plan.kind)).to eq(0)
    expect(attempt.claim_expires_at).to eq(attempt.claimed_at + first_pass + DailyExercise::WRITE_MARGIN)
  end

  it "expires a claim after its provider budget and write margin" do
    budget = CallProfiles.worst_case_seconds_for("review_response")
    grading = described_class.new(status: "grading", claimed_at: Time.current.floor(6))
    deadline = grading.claimed_at + budget + DailyExercise::WRITE_MARGIN
    expect(grading.claim_expires_at).to eq(deadline)
    travel_to(deadline - 1.second) { expect(grading).not_to be_retryable }
    travel_to(deadline, with_usec: true) { expect(grading).to be_retryable }
    expect(described_class.new(status: "generation_failed")).to be_retryable
    expect(described_class.new(status: "grading_failed")).to be_retryable
    expect(described_class.new(status: "ready")).not_to be_retryable
  end

  it "enforces atomic phase data in PostgreSQL" do
    persisted_id = attempt.id
    [
      { status: "unknown" }, { status: "ready", claimed_at: nil, artifact: artifact },
      { status: "generating", claimed_at: nil }, { status: "ready", claimed_at: nil, artifact: [], target: target },
      { status: "completed", claimed_at: nil, artifact: artifact, target: target, answer: "answer", result: [] }
    ].each do |change|
      expect do
        described_class.transaction(requires_new: true) { described_class.where(id: persisted_id).update_all(change) }
      end.to raise_error(ActiveRecord::StatementInvalid, /check constraint/)
    end
  end

  it "cascades through bulk finding deletion and account deletion without touching another learner" do
    leaving = attempt
    other = create_user_with_key(email: "other-attempt@example.com")
    remaining = described_class.create!(finding_practice: finding_for(other), language: "ruby_rails", status: "generation_failed")
    expect(AccountDeletion.call(user).status).to eq(:deleted)
    expect(described_class.exists?(leaving.id)).to be(false)
    expect(other.finding_practice_attempts.sole).to eq(remaining)
    FindingPractice.where(id: remaining.finding_practice_id).delete_all
    expect(described_class.exists?(remaining.id)).to be(false)
  end
end
