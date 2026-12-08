require "rails_helper"

RSpec.describe "Immediate finding concurrency" do
  include AuthHelpers
  include FindingSourceFixtures
  self.use_transactional_tests = false

  let!(:user) { create_fake_provider_user(email: "immediate-race@example.com") }
  let!(:original) { finding_source_response(user) }
  let!(:source) { FindingSource.for(original, "code_review") }
  let(:provider) { instance_double(AiService) }

  before { allow(AiService).to receive(:for).with(user).and_return(provider) }

  let(:artifact) do
    { "snippet" => "receipts.map { |receipt| receipt.shop.name }", "question" => "Trace the query count.",
      "concept" => source.concept, "pitched_at" => user.kind_rungs.fetch(source.section_key) }
  end
  let(:target) { FindingJudgment.target_for(source, artifact, "receipt.shop") }
  let(:judged) do
    AiService::JudgedSet.new(problem_set: { source.section_key => artifact }, finding_target: target, dropped_sections: [], outcomes: {}, plan_notes: {})
  end

  after { AccountDeletion.call(user) if User.exists?(user.id) }

  def start = ImmediateFindingPractice.start(user: user, response_id: original.id, section_key: source.section_key, finding_key: source.finding_key)
  def submit(attempt, answer) = ImmediateFindingPractice.submit(user: user, attempt_id: attempt.id, answer: answer)

  def while_provider_waits(provider, operation, reply, first_request)
    entered, release = Queue.new, Queue.new
    allow(provider).to receive(operation) do
      entered << ActiveRecord::Base.connection.select_value("SELECT pg_backend_pid()")
      raise "Provider was not released" unless release.pop(timeout: 10)

      reply
    end

    ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
      first = CallerZoneThread.start { ActiveRecord::Base.connection_pool.with_connection { first_request.call } }
      begin
        first_pid = entered.pop(timeout: 10)
        expect(first_pid).to be_present
        User.transaction do
          connection = ActiveRecord::Base.connection
          connection.execute("SET LOCAL lock_timeout = '2s'")
          expect(connection.select_value("SELECT pg_backend_pid()")).not_to eq(first_pid)
          yield
        end
      ensure
        release << true
        first.join
      end
      first.value
    end
  end

  it "allows a competing start to resume the one claimed attempt during generation" do
    first = while_provider_waits(provider, :generate_judged_exercise, judged, -> { start }) do
      busy = start
      expect(busy.status).to eq(:busy)
      expect(user.finding_practice_attempts.sole).to eq(busy.attempt)
      expect(busy.attempt).to have_attributes(status: "generating", artifact: nil, answer: nil)
    end
    expect(first.status).to eq(:ready)
    expect(user.finding_practice_attempts.sole).to have_attributes(artifact: artifact, target: target)
    expect(provider).to have_received(:generate_judged_exercise).once
  end

  it "freezes the first submission and returns busy to a competing submit without a second grade" do
    allow(provider).to receive(:generate_judged_exercise).and_return(judged)
    attempt = start.attempt
    answer = "Each receipt loads its shop separately."
    result = { "outcome" => "addressed", "feedback" => "You traced the per-receipt query.", "artifact_quote" => "receipt.shop", "answer_quote" => answer }

    first = while_provider_waits(provider, :grade_immediate_finding, result, -> { submit(attempt, answer) }) do
      busy = submit(attempt, "Replace the original answer.")
      expect(busy.status).to eq(:busy)
      expect(busy.attempt).to have_attributes(status: "grading", answer: answer, result: nil)
    end
    expect(first.status).to eq(:completed)
    expect(user.finding_practice_attempts.sole).to have_attributes(answer: answer, result: result)
    expect(provider).to have_received(:grade_immediate_finding).once
  end
end
