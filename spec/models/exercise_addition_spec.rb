require "rails_helper"

RSpec.describe ExerciseAddition, type: :model do
  let(:user) { create_user_with_key }
  let(:exercise) { create_exercise_for(user) }

  def create_exercise_for(owner)
    DailyExercise.create!(user: owner, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                          problem_set: { "code_review" => { "question" => "What would you change?" } })
  end

  def attributes_for(set = exercise, **overrides)
    { daily_exercise_id: set.id, request_uuid: SecureRandom.uuid, kind: "pattern", draft_scope: set.draft_scope,
      date: set.date }.merge(overrides)
  end

  it "offers only absent eligible kinds and preserves the single-fourth limit" do
    user.update!(excluded_section_kinds: %w[challenge])
    exercise.update!(section_order: %w[code_review plan_review],
      problem_set: { "code_review" => {}, "plan_review" => {}, "parsons_problem" => {} })

    kinds = described_class.available_kinds(user, exercise).map(&:key)

    expect(kinds).to include("pattern", "design_comparison", "challenge")
    expect(KindPreferences.offered_to(user)).not_to include(ExerciseSection::Challenge)
    expect(kinds).not_to include("code_review", "plan_review", "ambiguity_hunt", "pseudocode_to_code", "parsons_problem")
  end

  it "offers PR review only for an available Ruby/Rails Code Review at its effective mid-level rung" do
    exercise.update!(section_order: %w[pattern], problem_set: { "pattern" => {} })
    user.update!(skill_level: "senior", section_kind_levels: { "code_review" => "mid_level" },
      locked_section_kinds: %w[code_review])
    expect(described_class.available_choices(user, exercise)).to include("code_review", "pr_review")

    exercise.update!(language: "javascript")
    expect(described_class.available_choices(user, exercise)).to include("code_review")
    expect(described_class.available_choices(user, exercise)).not_to include("pr_review")
    exercise.update!(language: "ruby_rails", problem_set: { "pattern" => {}, "code_review" => {} })
    expect(described_class.available_choices(user, exercise)).not_to include("pr_review")
    exercise.update!(problem_set: { "pattern" => {} })
    user.update!(section_kind_levels: { "code_review" => "junior" })
    expect(described_class.available_choices(user, exercise)).not_to include("pr_review")
  end

  it "maps a named choice back to its declaring kind and keeps an ordinary choice unqualified" do
    variant = ExerciseSection::CodeReview.addition_variant
    expect(variant.key).to eq("pr_review")
    allow(ExerciseSection::CodeReview).to receive(:addition_variant).and_return(nil)
    allow(ExerciseSection::Pattern).to receive(:addition_variant).and_return(variant)
    operation = described_class.new(choice_key: variant.key)
    expect(operation).to have_attributes(kind: "pattern", requested_variant: variant.key)
    operation.choice_key = "challenge"
    expect(operation).to have_attributes(kind: "challenge", requested_variant: nil)
  end

  it "offers nothing once the committed manifest reaches capacity" do
    keys = %w[code_review design_comparison pattern challenge]
    exercise.update!(section_order: keys, problem_set: keys.index_with { {} })

    expect(described_class.available_kinds(user, exercise)).to be_empty
    expect(described_class.available_choices(user, exercise)).to be_empty
  end

  it "stores a queued request against its exercise" do
    attributes = attributes_for
    addition = described_class.create!(attributes)

    expect(addition.reload).to have_attributes(**attributes, status: "queued", claimed_at: nil)
    expect(addition.daily_exercise).to eq(exercise)
  end

  it "enforces UUID uniqueness per exercise even after an operation settles" do
    attributes = attributes_for(status: "failed")
    described_class.create!(attributes)

    expect do
      described_class.transaction(requires_new: true) { described_class.insert_all!([ attributes ]) }
    end.to raise_error(ActiveRecord::RecordNotUnique)

    other = create_exercise_for(create_user_with_key(email: "another-addition@example.com"))
    expect(described_class.create!(attributes_for(other, request_uuid: attributes[:request_uuid]))).to be_persisted
  end

  it "prevents a second active request while either a queued or running request exists" do
    addition = described_class.create!(attributes_for)

    expect do
      described_class.transaction(requires_new: true) { described_class.insert_all!([ attributes_for ]) }
    end.to raise_error(ActiveRecord::RecordNotUnique)

    addition.update!(status: "running", claimed_at: Time.current)
    expect do
      described_class.transaction(requires_new: true) { described_class.insert_all!([ attributes_for ]) }
    end.to raise_error(ActiveRecord::RecordNotUnique)

    addition.update!(status: "failed", claimed_at: nil)
    expect(described_class.create!(attributes_for)).to be_persisted
  end

  it "does not accept an unrecognized kind or status" do
    addition = described_class.new(attributes_for(kind: "retired_kind", status: "unknown"))

    expect(addition).not_to be_valid
    expect(addition.errors.attribute_names).to contain_exactly(:kind, :status)
  end

  it "deletes requests with an individually destroyed exercise" do
    addition = described_class.create!(attributes_for)

    exercise.destroy!

    expect(described_class.exists?(addition.id)).to be(false)
  end
end
