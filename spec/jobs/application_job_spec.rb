require "rails_helper"

RSpec.describe ApplicationJob, type: :model do
  include ActiveJob::TestHelper

  let(:user) { create_fake_provider_user }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current, section_order: [ "architecture" ],
      problem_set: { "architecture" => { "concept" => "build_vs_buy", "question" => "Which option fits?" } })
  end

  let(:queue_calls) do
    {
      PrepareDailyRecallJob => -> { PrepareDailyRecallJob.queue_for_new_set(user, exercise) },
      GenerateConceptReferenceJob => -> { GenerateConceptReferenceJob.queue_for_new_set(user, exercise) },
      ExtractLearnerItemsJob => -> { ExtractLearnerItemsJob.queue(user, exercise, ExtractLearnerItemsJob::EARLY) }
    }
  end

  before do
    stub_env("DYNAMIC_RECALL" => "1")
    allow(Rails.logger).to receive(:error)
    allow(ConceptReference).to receive(:missing_for).and_return([ %w[build_vs_buy ruby_rails] ])
  end

  it "names the failed-enqueue errors once" do
    expect(described_class::ENQUEUE_FAILURES)
      .to contain_exactly(SolidQueue::Job::EnqueueError, ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed)
  end

  it "logs each failed-enqueue error from every job that queues after a save, and lets other errors through" do
    queue_calls.each do |job, call|
      described_class::ENQUEUE_FAILURES.each do |error|
        allow(job).to receive(:set).and_raise(error, "queue down")
        expect(&call).not_to raise_error, "#{job} raised #{error}"
      end

      allow(job).to receive(:set).and_raise(ActiveRecord::StatementInvalid, "PG::UndefinedColumn")
      expect(&call).to raise_error(ActiveRecord::StatementInvalid)
    end
  end
end
