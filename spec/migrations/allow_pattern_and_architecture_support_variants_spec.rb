require "rails_helper"

RSpec.describe "Requested Pattern and Architecture support variant storage" do
  let(:user) { User.create!(email: "pattern-variant-add@example.com") }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[challenge], problem_set: { "challenge" => { "question" => "Write it." } })
  end
  let(:variants) do
    { "pattern" => %w[pattern_guided pattern_independent],
      "architecture" => %w[architecture_guided architecture_independent] }
  end

  def insert(variant, kind:, status: "succeeded")
    ExerciseAddition.insert_all!([ { daily_exercise_id: exercise.id, request_uuid: SecureRandom.uuid,
      date: exercise.date, draft_scope: exercise.draft_scope, kind: kind, requested_variant: variant, status: status } ])
  end

  def migrate(direction)
    require Rails.root.join("db/migrate/20261214120000_allow_pattern_and_architecture_support_variants").to_s
    ActiveRecord::Migration.suppress_messages { AllowPatternAndArchitectureSupportVariants.new.migrate(direction) }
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

  it "accepts each new variant only with its own kind and keeps every earlier rule" do
    migrate(:down)
    migrate(:up)

    variants.each do |kind, keys|
      keys.each { |key| insert(key, kind: kind) }
      keys.each { |key| expect_rejected(key, kind: "system_design") }
    end
    expect_rejected("pattern_guided", kind: "architecture")
    expect_rejected("architecture_independent", kind: "pattern")
    insert("system_design_guided", kind: "system_design")
    insert("debugging_independent", kind: "debugging")
    insert("test_file", kind: "code_review")
    expect_rejected("system_design_guided", kind: "pattern")
    expect_rejected("unrecognized", kind: "pattern")
  end

  it "keeps older requests through upgrade and restores the previous rules on rollback" do
    migrate(:down)
    insert(nil, kind: "pattern")
    insert("system_design_guided", kind: "system_design", status: "queued")
    old_requests = exercise.exercise_additions.order(:id).map(&:attributes)
    expect_rejected("pattern_guided", kind: "pattern")

    migrate(:up)
    expect(exercise.exercise_additions.order(:id).map(&:attributes)).to eq(old_requests)
    migrate(:down)
    expect(exercise.exercise_additions.order(:id).map(&:attributes)).to eq(old_requests)
    expect_rejected("architecture_guided", kind: "architecture")
  end

  it "refuses rollback while a request names a Pattern or Architecture variant" do
    insert("architecture_independent", kind: "architecture", status: "failed")
    original = exercise.exercise_additions.sole.attributes

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /Pattern or Architecture/)

    expect(exercise.exercise_additions.sole.attributes).to eq(original)
  end
end
