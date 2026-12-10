require "rails_helper"

RSpec.describe "Requested Code Review type storage" do
  let(:user) { User.create!(email: "code-review-type-add@example.com") }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Explain the pattern." } })
  end
  let(:types) { %w[application_code test_file schema_review multi_file] }

  def insert(variant, kind: "code_review", status: "succeeded")
    ExerciseAddition.insert_all!([ { daily_exercise_id: exercise.id, request_uuid: SecureRandom.uuid,
      date: exercise.date, draft_scope: exercise.draft_scope, kind: kind, requested_variant: variant, status: status } ])
  end

  def migrate(direction)
    require Rails.root.join("db/migrate/20261210120100_allow_code_review_types_on_exercise_additions").to_s
    ActiveRecord::Migration.suppress_messages { AllowCodeReviewTypesOnExerciseAdditions.new.migrate(direction) }
  end

  def expect_rejected(variant, kind: "code_review")
    expect do
      ExerciseAddition.transaction(requires_new: true) { insert(variant, kind: kind) }
    end.to raise_error(ActiveRecord::StatementInvalid, /exercise_additions_requested_variant/)
  end

  it "accepts each Code Review type only as Code Review and still rejects unknown variants" do
    migrate(:down)
    migrate(:up)

    types.each { |type| insert(type) }
    expect(exercise.exercise_additions.pluck(:requested_variant)).to match_array(types)
    types.each { |type| expect_rejected(type, kind: "challenge") }
    expect_rejected("unrecognized")
  end

  it "keeps older requests through upgrade and restores the previous rules on rollback" do
    migrate(:down)
    insert(nil, kind: "challenge")
    insert("pr_review")
    insert("bug_hunt", status: "queued")
    old_requests = exercise.exercise_additions.order(:id).map(&:attributes)
    expect_rejected("test_file")

    migrate(:up)
    expect(exercise.exercise_additions.order(:id).map(&:attributes)).to eq(old_requests)
    migrate(:down)
    expect(exercise.exercise_additions.order(:id).map(&:attributes)).to eq(old_requests)
    expect_rejected("multi_file")
  end

  it "refuses rollback while a request names a Code Review type" do
    insert("schema_review", status: "failed")
    original = exercise.exercise_additions.sole.attributes

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /Code Review type/)

    expect(exercise.exercise_additions.sole.attributes).to eq(original)
    insert("test_file")
  end
end
