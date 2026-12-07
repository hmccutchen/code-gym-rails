require "rails_helper"

RSpec.describe ExerciseAdditionLifecycle do
  include AuthHelpers

  let(:user) { create_fake_provider_user }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[code_review], problem_set: { "code_review" => { "question" => "Review this" } })
  end
  let!(:response) { DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, answers: {}) }
  let(:addition) do
    exercise.exercise_additions.create!(request_uuid: SecureRandom.uuid, kind: "pattern",
      draft_scope: exercise.draft_scope, date: exercise.date)
  end

  def tables_locked
    tables = []
    record = ->(*, payload) { tables << payload[:sql][/FROM "(\w+)"/, 1] if payload[:sql].match?(/FOR (UPDATE|SHARE)/) }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record") { yield }
    tables.chunk_while { |first, second| first == second }.map(&:first)
  end

  it "keys the advisory lock by exercise" do
    expect(described_class.claim_key(exercise)).to eq("exercise_addition/#{exercise.id}")
  end

  it "yields the user, exercise and response, locking them in that order" do
    yielded = nil

    order = tables_locked { described_class.with_locked(exercise) { |*records| yielded = records } }

    expect(yielded).to eq([ user, exercise, response ])
    expect(order).to eq(%w[users daily_exercises daily_responses])
  end

  it "yields nothing for a missing exercise" do
    expect { |block| described_class.with_locked(nil, &block) }.not_to yield_control
  end

  it "locks the addition after the user, exercise and response when recovering" do
    addition.update!(status: "running", claimed_at: DailyExercise::REGENERATION_STALE_AFTER.ago - 1.second)
    result = nil

    order = tables_locked { result = described_class.recover!(exercise) }

    expect(result).to eq(:recovered)
    expect(order).to eq(%w[users daily_exercises daily_responses exercise_additions])
  end

  it "locks the addition last when failing a claim" do
    token = addition.claim_once!

    order = tables_locked { described_class.fail!(addition, claim: token) }

    expect(addition.reload.status).to eq("failed")
    expect(order).to eq(%w[users daily_exercises daily_responses exercise_additions])
  end
end
