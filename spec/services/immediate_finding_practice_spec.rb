require "rails_helper"

RSpec.describe ImmediateFindingPractice do
  include AuthHelpers
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  let(:response) { finding_source_response(user, date: Date.yesterday) }
  let(:source) { FindingSource.for(response, "code_review") }
  let(:artifact) { { "snippet" => "payments.map { |payment| payment.merchant.id }", "question" => "How does query cost grow?",
    "concept" => source.concept, "pitched_at" => user.kind_rungs.fetch("code_review") } }
  let(:quote) { "payment.merchant" }
  let(:target) { FindingJudgment.target_for(source, artifact, quote) }
  let(:judged) { AiService::JudgedSet.new(problem_set: { "code_review" => artifact }, finding_target: target,
    dropped_sections: [], outcomes: {}, plan_notes: {}) }
  let(:answer) { "The merchant is loaded once per payment." }
  let(:review) { { "outcome" => "addressed", "feedback" => "You traced the repeated merchant fetch.", "artifact_quote" => quote, "answer_quote" => answer } }
  let(:reviewer) { instance_double(AiService) }

  def start = described_class.start(user: user, response_id: response.id, section_key: source.section_key, finding_key: source.finding_key)
  def submit(attempt, input = answer) = described_class.submit(user: user, attempt_id: attempt.id, answer: input)
  def retry_attempt(attempt) = described_class.retry(user: user, attempt_id: attempt.id)

  before do
    allow(reviewer).to receive(:generate_judged_exercise).and_return(judged)
    allow(AiService).to receive(:for).with(user).and_return(reviewer)
    allow(reviewer).to receive(:grade_immediate_finding).and_return(review)
  end

  it "generates one private attempt and resumes it without changing the ordinary work or a scheduled finding" do
    practice = response.finding_practices.create!(source.to_h.slice(*FindingPractice::SOURCE_FIELDS).merge(status: "scheduled", scheduled_at: Time.current))
    original = [ response.attributes, response.daily_exercise.attributes, practice.attributes, user.attributes ]
    first = start
    expect(first.status).to eq(:ready)
    expect(first.attempt.reload).to have_attributes(artifact: artifact, target: target, answer: nil)
    expect(start.attempt).to eq(first.attempt)
    expect(reviewer).to have_received(:generate_judged_exercise).once
    expect(submit(first.attempt).status).to eq(:completed)
    expect(submit(first.attempt, "Different answer").status).to eq(:completed)
    expect(reviewer).to have_received(:grade_immediate_finding).once
    expect(first.attempt.reload).to have_attributes(answer: answer, result: review, claimed_at: nil)
    expect([ response.reload.attributes, response.daily_exercise.reload.attributes, practice.reload.attributes, user.reload.attributes ]).to eq(original)
    expect(user.daily_exercises.count).to eq(1)
    expect(user.daily_responses.count).to eq(1)
  end

  it "withholds an in-flight exercise and rejects another generation after the original claim is contested" do
    allow(reviewer).to receive(:generate_judged_exercise) do
      contest_missed_claim(response)
      judged
    end
    attempt = start.attempt.reload
    expect(attempt).to have_attributes(status: "generation_failed", artifact: nil, target: nil)
    expect(retry_attempt(attempt).status).to eq(:stale)
    expect(start.status).to eq(:stale)
    expect(reviewer).to have_received(:generate_judged_exercise).once
  end

  it "lets the learner finish the exercise already delivered before an objection" do
    attempt = start.attempt
    contest_missed_claim(response)
    expect(submit(attempt).status).to eq(:completed)
    expect(attempt.reload).to have_attributes(answer: answer, result: review)
  end

  it "ignores a concurrent start and discards a late result after a stale-claim retry" do
    calls = 0
    allow(reviewer).to receive(:generate_judged_exercise) do
      calls += 1
      if calls == 1
        busy = start
        expect(busy.status).to eq(:busy)
        expect(retry_attempt(busy.attempt).status).to eq(:busy)
        busy.attempt.update!(claimed_at: 2.days.ago)
        expect(retry_attempt(busy.attempt).status).to eq(:ready)
        raise ProviderError::TimeoutError, "old operation"
      end
      judged
    end
    outcome = start
    expect(outcome.error).to be_nil
    expect(outcome.attempt.reload).to have_attributes(status: "ready", target: target)
    expect(calls).to eq(2)
    expect(user.finding_practice_attempts.count).to eq(1)
  end

  it "keeps a failed grade retryable with exactly the first submitted answer" do
    attempt = start.attempt
    allow(reviewer).to receive(:grade_immediate_finding).and_raise(ProviderError::TimeoutError)
    expect(submit(attempt).status).to eq(:grading_failed)
    expect(submit(attempt, "Replacement text").status).to eq(:grading_failed)
    expect(start.attempt).to eq(attempt)
    allow(reviewer).to receive(:grade_immediate_finding) do |_, claimed, claim:|
      expect(claimed.reload).to have_attributes(status: "grading", claimed_at: claim, answer: answer)
      expect(submit(attempt, "Changed").status).to eq(:busy)
      review
    end
    expect(retry_attempt(attempt).status).to eq(:completed)
    expect(attempt.reload.answer).to eq(answer)
  end

  it "rejects invalid or excessive answers before billing and leaves the attempt ready" do
    attempt = start.attempt
    [ nil, {}, " \u200b ", "a" * (FindingPracticeAttempt::MAX_ANSWER_LENGTH + 1), "\u0344" * FindingPracticeAttempt::MAX_ANSWER_LENGTH ].each do |input|
      expect(submit(attempt, input).status).to eq(:invalid_answer)
    end
    expect(attempt.reload).to have_attributes(status: "ready", answer: nil)
    expect(reviewer).not_to have_received(:grade_immediate_finding)
  end

  it "discards generation after a change of credentials and allows one explicit retry" do
    allow(reviewer).to receive(:generate_judged_exercise) do
      user.store_api_key(user.api_key, provider: user.provider)
      user.save!
      judged
    end
    rejected = start
    expect(rejected.attempt.reload).to have_attributes(status: "generation_failed", artifact: nil, target: nil)
    expect(start.status).to eq(:generation_failed)
    allow(reviewer).to receive(:generate_judged_exercise).and_return(judged)
    expect(retry_attempt(rejected.attempt).status).to eq(:ready)
  end

  it "keeps an already displayed schedule action valid while an immediate generation is underway" do
    token = FindingPractice.state_token(nil)
    allow(reviewer).to receive(:generate_judged_exercise) do
      action = FindingPracticeAction.new(user: user, response_id: response.id, input: {
        intent: "schedule", section_key: source.section_key, finding_key: source.finding_key, expected_state: token
      })
      expect(action.call).to eq(:scheduled)
      judged
    end
    expect(start.status).to eq(:ready)
    expect(user.finding_practices.sole.status).to eq("scheduled")
  end

  it "rejects an unstarted resolved finding, while allowing a previous ready attempt to resume" do
    practice = response.finding_practices.create!(source.to_h.slice(*FindingPractice::SOURCE_FIELDS).merge(status: "resolved"))
    expect(start.status).to eq(:stale)
    expect(reviewer).not_to have_received(:generate_judged_exercise)
    practice.update!(status: "available")
    existing = start.attempt
    practice.update!(status: "resolved")
    expect(start.attempt).to eq(existing)
  end

  it "drops a grade that returns after the grade credential is replaced" do
    attempt = start.attempt
    allow(reviewer).to receive(:grade_immediate_finding) do
      user.store_api_key(user.api_key, provider: user.provider)
      user.save!
      review
    end
    expect(submit(attempt).status).to eq(:grading_failed)
    expect(attempt.reload).to have_attributes(answer: answer, result: nil)
  end

  it "discards repair advice for a grading credential replaced during the failed call" do
    attempt = start.attempt
    allow(reviewer).to receive(:grade_immediate_finding) do
      user.store_api_key(user.api_key, provider: user.provider)
      user.save!
      raise ProviderError::AuthenticationError
    end
    expect(submit(attempt)).to have_attributes(status: :grading_failed, error: nil)
  end

  it "drops a result returned after its claim expires even without a second claimant" do
    allow(reviewer).to receive(:generate_judged_exercise) do
      travel(2.days)
      judged
    end
    expect(start.status).to eq(:generation_failed)
    expect(user.finding_practice_attempts.sole.artifact).to be_nil
  end

  it "rejects a substituted artifact even when its concept and finding key match" do
    allow(reviewer).to receive(:generate_judged_exercise).and_return(
      judged.with(problem_set: { "code_review" => artifact.merge("question" => "A new question") }))
    expect(start.status).to eq(:generation_failed)
    expect(user.finding_practice_attempts.sole.artifact).to be_nil
  end

  it "does not publish a grade if the original source was withdrawn during the call" do
    attempt = start.attempt
    allow(reviewer).to receive(:grade_immediate_finding) do
      response.update!(ai_review: response.ai_review.deep_merge("code_review" => { "ungradable" => true }))
      review
    end
    submit(attempt)
    expect(attempt.reload).to have_attributes(status: "grading_failed", result: nil, answer: answer)
    expect(retry_attempt(attempt).status).to eq(:stale)
    expect(reviewer).to have_received(:grade_immediate_finding).once
  end

  it "leaves a deleted account and its attempt deleted when provider work returns" do
    allow(reviewer).to receive(:generate_judged_exercise) do
      AccountDeletion.call(user)
      judged
    end
    result = start
    expect(result).to have_attributes(status: :stale, attempt: nil)
    expect(FindingPracticeAttempt.count).to eq(0)
    expect(User.exists?(user.id)).to be(false)
  end

  it "resumes the original artifact on another date and grades it without adding a daily set" do
    attempt = start.attempt
    travel(1.week) do
      expect(start.attempt).to eq(attempt)
      expect(submit(attempt).status).to eq(:completed)
    end
    expect(reviewer).to have_received(:generate_judged_exercise).once
    expect(user.daily_exercises.pluck(:date)).to eq([ response.date ])
    expect(user.daily_responses.pluck(:id)).to eq([ response.id ])
  end

  it "refuses guessed or stale identities without starting provider work" do
    other = create_fake_provider_user
    expect { described_class.start(user: other, response_id: response.id, section_key: source.section_key, finding_key: source.finding_key) }
      .to raise_error(ActiveRecord::RecordNotFound)
    expect(described_class.start(user: user, response_id: response.id, section_key: source.section_key, finding_key: "changed").status).to eq(:stale)
    expect(reviewer).not_to have_received(:generate_judged_exercise)
    attempt = start.attempt
    expect { described_class.submit(user: other, attempt_id: attempt.id, answer: answer) }.to raise_error(ActiveRecord::RecordNotFound)
    expect { described_class.retry(user: other, attempt_id: attempt.id) }.to raise_error(ActiveRecord::RecordNotFound)
    expect(attempt.reload.status).to eq("ready")
  end
end
