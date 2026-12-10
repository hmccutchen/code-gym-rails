require "rails_helper"

RSpec.describe "Requested support variant storage" do
  let(:user) { User.create!(email: "support-variant-add@example.com") }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Explain the pattern." } })
  end
  let(:variants) do
    { "system_design" => %w[system_design_guided system_design_independent],
      "debugging" => %w[debugging_guided debugging_independent] }
  end

  def insert(variant, kind:, status: "succeeded")
    ExerciseAddition.insert_all!([ { daily_exercise_id: exercise.id, request_uuid: SecureRandom.uuid,
      date: exercise.date, draft_scope: exercise.draft_scope, kind: kind, requested_variant: variant, status: status } ])
  end

  def migrate(direction)
    require Rails.root.join("db/migrate/20261210130000_allow_support_variants_on_exercise_additions").to_s
    ActiveRecord::Migration.suppress_messages { AllowSupportVariantsOnExerciseAdditions.new.migrate(direction) }
  end

  def expect_rejected(variant, kind:)
    expect do
      ExerciseAddition.transaction(requires_new: true) { insert(variant, kind: kind) }
    end.to raise_error(ActiveRecord::StatementInvalid, /exercise_additions_requested_variant/)
  end

  it "names the same variant keys the kinds register" do
    variants.each do |kind, keys|
      expect(ExerciseSection.find(kind).support_variants.map(&:key)).to eq(keys)
    end
  end

  it "accepts each support variant only with its own kind and keeps the Code Review rules" do
    migrate(:down)
    migrate(:up)

    variants.each do |kind, keys|
      keys.each { |key| insert(key, kind: kind) }
      keys.each { |key| expect_rejected(key, kind: "code_review") }
    end
    expect_rejected("system_design_guided", kind: "debugging")
    expect_rejected("debugging_independent", kind: "system_design")
    expect_rejected("pr_review", kind: "system_design")
    insert("pr_review", kind: "code_review")
    insert("test_file", kind: "code_review")
    expect_rejected("unrecognized", kind: "code_review")
  end

  it "keeps older requests through upgrade and restores the previous rules on rollback" do
    migrate(:down)
    insert(nil, kind: "challenge")
    insert("bug_hunt", kind: "code_review", status: "queued")
    old_requests = exercise.exercise_additions.order(:id).map(&:attributes)
    expect_rejected("debugging_guided", kind: "debugging")

    migrate(:up)
    expect(exercise.exercise_additions.order(:id).map(&:attributes)).to eq(old_requests)
    migrate(:down)
    expect(exercise.exercise_additions.order(:id).map(&:attributes)).to eq(old_requests)
    expect_rejected("system_design_guided", kind: "system_design")
  end

  it "refuses rollback while a request names a support variant" do
    insert("debugging_independent", kind: "debugging", status: "failed")
    original = exercise.exercise_additions.sole.attributes

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /Guided or Independent/)

    expect(exercise.exercise_additions.sole.attributes).to eq(original)
  end
end
