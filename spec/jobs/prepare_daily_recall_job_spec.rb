require "rails_helper"

RSpec.describe PrepareDailyRecallJob, type: :model do
  include ActiveJob::TestHelper

  let(:user) { create_fake_provider_user }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current, section_order: [ "architecture" ],
      problem_set: { "architecture" => { "concept" => "build_vs_buy", "question" => "Which option fits?" } })
  end

  it "queues nothing while the switch is off" do
    stub_env("DYNAMIC_RECALL" => nil)
    expect { described_class.queue_for_new_set(user, exercise) }.not_to have_enqueued_job(described_class)

    stub_env("DYNAMIC_RECALL" => "true")
    expect { described_class.queue_for_new_set(user, exercise) }.not_to have_enqueued_job(described_class)
  end

  it "queues one background job on the provider queue once the switch is on" do
    stub_env("DYNAMIC_RECALL" => "1")
    expect { described_class.queue_for_new_set(user, exercise) }
      .to have_enqueued_job(described_class).with(user_id: user.id, exercise_id: exercise.id).on_queue("provider_calls")
      .at_priority(JobPriority::BACKGROUND)
  end

  it "keeps the saved set when the queue refuses the job" do
    stub_env("DYNAMIC_RECALL" => "1")
    allow(described_class).to receive(:set).and_raise(ActiveRecord::ConnectionNotEstablished)
    expect { described_class.queue_for_new_set(user, exercise) }.not_to raise_error
  end

  it "prepares through the learner's own provider route, and does nothing once the switch is off again" do
    allow(DailyRecallPreparation).to receive(:call).and_return(:skipped)

    stub_env("DYNAMIC_RECALL" => nil)
    described_class.perform_now(user_id: user.id, exercise_id: exercise.id)
    expect(DailyRecallPreparation).not_to have_received(:call)

    stub_env("DYNAMIC_RECALL" => "1")
    described_class.perform_now(user_id: user.id, exercise_id: exercise.id)
    expect(DailyRecallPreparation).to have_received(:call)
      .with(user_id: user.id, exercise_id: exercise.id, provider: an_instance_of(DailyRecallPreparation::Provider))
  end

  it "makes no call for a deleted account or one without a usable provider" do
    stub_env("DYNAMIC_RECALL" => "1")
    allow(DailyRecallPreparation).to receive(:call)
    described_class.perform_now(user_id: -1, exercise_id: exercise.id)

    user.update_columns(api_keys: nil, provider: nil)
    expect { described_class.perform_now(user_id: user.id, exercise_id: exercise.id) }.not_to raise_error
    expect(DailyRecallPreparation).not_to have_received(:call)
  end
end
