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

  it "counts only a running reservation older than the preparation window as abandoned" do
    row = described_class.new(attributes.merge(source: "dynamic", status: "running", selected_at: DailyRecall::PREPARATION_STALE_AFTER.ago - 1.second))

    expect(row.preparation_abandoned?).to be(true)
    expect(row.tap { |recall| recall.selected_at = 1.minute.ago }.preparation_abandoned?).to be(false)
    expect(row.tap { |recall| recall.assign_attributes(status: "ready", selected_at: 1.day.ago) }.preparation_abandoned?).to be(false)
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

  context "with a generated question" do
    let(:payload) do
      {
        "schema_version" => 1, "concept" => "open_closed", "bucket" => "ruby_rails", "purpose" => "reinforcement",
        "stem" => "Which change preserves working behavior?",
        "choices" => [
          { "id" => "c", "text" => "Extend a stable interface" },
          { "id" => "a", "text" => "Remove the working code" },
          { "id" => "b", "text" => "Update each existing caller" }
        ],
        "correct_choice_id" => "c", "explanation" => "An extension can preserve the existing implementation."
      }
    end
    let(:attributes) do
      {
        user: user, daily_exercise: exercise, date: Date.current, source: "dynamic",
        question_id: SecureRandom.uuid, question_version: 1, draft_scope: exercise.draft_scope,
        manifest_revision: exercise.manifest_revision, status: "ready", selected_at: Time.current,
        question_payload: payload
      }
    end

    it "loads the stored question and serializes only the public fields in display order" do
      recall = described_class.create!(attributes).reload

      expect(recall.question.public_payload).to eq(id: recall.question_id, version: 1,
        stem: payload.fetch("stem"), choices: payload.fetch("choices"))
      expect(recall.question.correct?("c")).to be(true)
      expect(recall.question.correct?("a")).to be(false)
      expect(recall.question.explanation).to eq(payload.fetch("explanation"))
      expect(recall.question.purpose).to eq("reinforcement")
      expect(recall.inspect).not_to include(payload.fetch("stem"), payload.fetch("explanation"))
    end

    it "preserves the persisted question against nested edits" do
      recall = described_class.create!(attributes)
      recall.question_payload["choices"][0]["text"] = "Changed"

      expect(recall.save).to be(false)
      expect(recall.reload.question_payload).to eq(payload)
      expect { recall.question.public_payload[:choices][0]["text"].replace("Changed") }.to raise_error(FrozenError)
    end

    it "preserves even an empty corrupted payload once it was stored" do
      recall = described_class.create!(attributes)
      described_class.where(id: recall.id).update_all(question_payload: {})

      expect(recall.reload.update(question_payload: payload)).to be(false)
      expect(recall.reload.question_payload).to eq({})
    end

    [ { question_version: 2 }, { question_id: "" } ].each do |identity|
      it "omits a saved question with invalid identity #{identity.inspect}" do
        expect(described_class.new(attributes.merge(identity))).not_to be_valid

        recall = described_class.create!(attributes)
        recall.offer!
        described_class.where(id: recall.id).update_all(identity)

        expect(recall.reload.question).to be_nil
        expect { recall.finish!(status: "invalidated") }.to change { recall.reload.status }.to("invalidated")
      end
    end

    it "records the first exposure only, at offer" do
      recall = described_class.create!(attributes)
      expect(recall.exposed_at).to be_nil

      freeze_time do
        recall.offer!
        expect(recall.reload).to have_attributes(status: "offered", exposed_at: Time.current)
      end
      exposed_at = recall.exposed_at

      travel 5.seconds do
        expect { recall.offer! }.not_to change { recall.reload.exposed_at }
        expect(recall.update(exposed_at: Time.current)).to be(false)
      end
      expect(recall.reload.exposed_at).to eq(exposed_at)
    end

    it "matches only the same exercise, scope, revision and local date" do
      recall = described_class.create!(attributes)
      expect(recall.snapshot_matches?(exercise)).to be(true)

      travel_to(Date.tomorrow.in_time_zone.noon) do
        exercise.update_columns(date: Date.current)
        expect(exercise.reload).to have_attributes(id: recall.daily_exercise_id, draft_scope: recall.draft_scope)
        expect(recall.snapshot_matches?(exercise)).to be(false)
      end
    end

    it "can withdraw an unused prepared question without exposure" do
      recall = described_class.create!(attributes)

      recall.withdraw!

      expect(recall.reload).to have_attributes(status: "unavailable", exposed_at: nil, question_payload: payload)
      expect(recall.completed_at).to be_present
      expect { recall.offer! }.not_to change { recall.reload.status }
    end

    it "loads historical static questions through the exact version" do
      question = RecallQuestionBank.all.first
      recall = described_class.create!(attributes.except(:source, :question_payload).merge(status: "offered",
        question_id: question.id, question_version: question.version, exposed_at: Time.current))

      expect(recall.reload.source).to eq("static")
      expect(recall.question).to eq(question)
    end

    {
      "pending" => { selected_at: nil, question_payload: nil },
      "running" => { question_payload: nil },
      "ready" => {},
      "unavailable" => { completed_at: true },
      "offered" => { exposed_at: true },
      "answered" => { exposed_at: true, completed_at: true, selected_choice: "c", result: "correct" },
      "uncertain" => { exposed_at: true, completed_at: true },
      "skipped" => { exposed_at: true, completed_at: true },
      "invalidated" => { exposed_at: true, completed_at: true }
    }.each do |status, state|
      it "deletes #{status} generated recall with its owner" do
        recall = described_class.create!(attributes.merge(status: status).merge(state.transform_values { |value| value == true ? Time.current : value }))

        expect { AccountDeletion.call(user) }.to change { described_class.exists?(recall.id) }.from(true).to(false)
      end
    end

    {
      "unknown schema" => ->(payload) { payload.merge("schema_version" => 99) },
      "unknown field" => ->(payload) { payload.merge("extra" => true) },
      "unknown concept" => ->(payload) { payload.merge("concept" => "not-a-concept") },
      "invalid purpose" => ->(payload) { payload.merge("purpose" => "review") },
      "oversized text" => ->(payload) { payload.merge("stem" => "x" * 10_000) },
      "invalid key" => ->(payload) { payload.merge("correct_choice_id" => "d") },
      "duplicate choices" => ->(payload) { payload.merge("choices" => [ payload["choices"][0] ] * 3) }
    }.each do |failure, corrupt|
      it "rejects #{failure} without blocking closure of a corrupt historical offer" do
        bad_payload = corrupt.call(payload)
        expect(described_class.new(attributes.merge(question_payload: bad_payload))).not_to be_valid

        recall = described_class.create!(attributes)
        recall.offer!
        described_class.where(id: recall.id).update_all(question_payload: bad_payload)
        expect(recall.reload.question).to be_nil

        recall.finish!(status: "invalidated")
        expect(recall.reload).to have_attributes(status: "invalidated", result: nil)
      end
    end
  end
end
