require "rails_helper"

RSpec.describe "Requested Bug Hunt storage" do
  let(:user) { User.create!(email: "bug-hunt-add@example.com") }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Explain the pattern." } })
  end

  def insert(variant, kind: "code_review", status: "succeeded")
    ExerciseAddition.insert_all!([ { daily_exercise_id: exercise.id, request_uuid: SecureRandom.uuid,
      date: exercise.date, draft_scope: exercise.draft_scope, kind: kind, requested_variant: variant, status: status } ])
  end

  def migrate(direction)
    require Rails.root.join("db/migrate/20261209160000_allow_bug_hunt_on_exercise_additions").to_s
    ActiveRecord::Migration.suppress_messages { AllowBugHuntOnExerciseAdditions.new.migrate(direction) }
  end

  def expect_rejected(variant, kind: "code_review")
    expect do
      ExerciseAddition.transaction(requires_new: true) { insert(variant, kind: kind) }
    end.to raise_error(ActiveRecord::StatementInvalid, /exercise_additions_requested_variant/)
  end

  it "accepts Bug Hunt only as Code Review and rejects unknown variants at the database" do
    migrate(:down)
    migrate(:up)

    insert("bug_hunt")
    expect(exercise.exercise_additions.sole).to have_attributes(kind: "code_review", requested_variant: "bug_hunt")
    expect_rejected("bug_hunt", kind: "challenge")
    expect_rejected("pr_review", kind: "challenge")
    expect_rejected("unrecognized")
  end

  it "preserves older requests through upgrade and restores the previous rules on rollback" do
    migrate(:down)
    insert(nil, kind: "challenge")
    insert("pr_review", status: "queued")
    old_requests = exercise.exercise_additions.order(:id).map(&:attributes)
    expect_rejected("bug_hunt")

    migrate(:up)
    expect(exercise.exercise_additions.order(:id).map(&:attributes)).to eq(old_requests)
    migrate(:down)
    expect(exercise.exercise_additions.order(:id).map(&:attributes)).to eq(old_requests)
    insert("pr_review")
    insert(nil)
    expect_rejected("bug_hunt")
  end

  %w[queued succeeded failed].each do |status|
    it "retains a #{status} Bug Hunt and its widened constraint when rollback is attempted" do
      insert("bug_hunt", status: status)
      original = exercise.exercise_additions.sole.attributes

      expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration)

      expect(exercise.exercise_additions.sole.attributes).to eq(original)
      insert("bug_hunt")
    end
  end
end
