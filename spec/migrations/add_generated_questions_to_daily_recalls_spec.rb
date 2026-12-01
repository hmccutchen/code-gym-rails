require "rails_helper"

RSpec.describe "Generated daily recall migration" do
  let(:user) { User.create!(email: "generated-recall-migration@example.com") }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current,
      problem_set: { "architecture" => { "question" => "Explain the choice." } })
  end
  let(:legacy_attributes) do
    {
      user_id: user.id, daily_exercise_id: exercise.id, date: Date.current, question_id: "legacy",
      question_version: 1, draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision,
      selected_at: Time.current, exposed_at: Time.current
    }
  end
  let(:pending_attributes) do
    legacy_attributes.merge(source: "dynamic", status: "pending", question_id: SecureRandom.uuid,
      selected_at: nil, exposed_at: nil)
  end

  def migrate(direction)
    require Rails.root.join("db/migrate/20261201120000_add_generated_questions_to_daily_recalls").to_s
    ActiveRecord::Migration.suppress_messages { AddGeneratedQuestionsToDailyRecalls.new.migrate(direction) }
  end

  def insert(attributes)
    DailyRecall.transaction(requires_new: true) { DailyRecall.insert_all!([ attributes ]) }
  end

  it "accepts pre-release insert columns and defaults to a historical static row" do
    insert(legacy_attributes)

    expect(DailyRecall.sole).to have_attributes(source: "static", question_id: "legacy", question_payload: nil, status: "offered")
  end

  it "enforces the existing date uniqueness for static and dynamic rows together" do
    insert(legacy_attributes)

    expect { insert(pending_attributes) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "rejects a dynamic pre-offer exposure and rejects an offer without a question" do
    expect { insert(pending_attributes.merge(exposed_at: Time.current)) }.to raise_error(ActiveRecord::CheckViolation)
    expect { insert(pending_attributes.merge(status: "offered", selected_at: Time.current, exposed_at: Time.current)) }
      .to raise_error(ActiveRecord::CheckViolation)
    expect { insert(pending_attributes) }.not_to raise_error
  end

  it "refuses to roll back over dynamic records and preserves their claim" do
    insert(pending_attributes)

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration)

    expect(DailyRecall.sole).to have_attributes(status: "pending", source: "dynamic")
  end

  it "can reverse the migration over only static data and then restore it" do
    insert(legacy_attributes)
    row = DailyRecall.sole
    attributes_before_migration = row.attributes

    migrate(:down)
    expect(DailyRecall.connection.columns(:daily_recalls).map(&:name)).not_to include("source", "question_payload")
    migrate(:up)

    expect(row.reload.attributes).to eq(attributes_before_migration)
  end
end
