require "rails_helper"

RSpec.describe DailyRecall, type: :model do
  let(:user) { create_fake_provider_user }
  let(:exercise) { user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current, problem_set: { "architecture" => { "question" => "Explain the choice." } }) }
  let(:attributes) do
    { user: user, daily_exercise: exercise, date: Date.current, question_id: "example", question_version: 1,
      draft_scope: exercise.draft_scope, manifest_revision: 1, selected_at: Time.current, exposed_at: Time.current }
  end

  it "requires terminal outcomes and offered state to have matching fields" do
    expect(described_class.new(attributes)).to be_valid
    expect(described_class.new(attributes.merge(status: "answered"))).not_to be_valid
    expect(described_class.new(attributes.merge(result: "correct"))).not_to be_valid
    expect(described_class.new(attributes.merge(status: "uncertain", completed_at: Time.current))).to be_valid
  end

  it "keeps the question and local date immutable" do
    row = described_class.create!(attributes)
    expect { row.update!(date: Date.tomorrow) }.to raise_error(ActiveRecord::ReadonlyAttributeError)
    expect { row.update!(question_id: "replacement") }.to raise_error(ActiveRecord::ReadonlyAttributeError)
  end

  it "enforces one row per account and local date in PostgreSQL" do
    described_class.create!(attributes)
    expect do
      described_class.transaction(requires_new: true) { described_class.create!(attributes) }
    end.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "refuses an exercise owned by another account" do
    other = create_fake_provider_user(email: "other@example.com")
    expect(described_class.new(attributes.merge(user: other))).not_to be_valid
  end
end
