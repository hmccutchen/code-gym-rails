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

  it "offers only absent eligible kinds, another fourth beside a fourth included" do
    user.update!(excluded_section_kinds: %w[challenge])
    exercise.update!(section_order: %w[code_review plan_review],
      problem_set: { "code_review" => {}, "plan_review" => {}, "parsons_problem" => {} })

    kinds = described_class.available_kinds(user, exercise).map(&:key)

    expect(kinds).to include("pattern", "design_comparison", "challenge", "ambiguity_hunt", "pseudocode_to_code")
    expect(KindPreferences.offered_to(user)).not_to include(ExerciseSection::Challenge)
    expect(kinds).not_to include("code_review", "plan_review", "parsons_problem")
  end

  it "offers the other fourths while the pair holds a fourth" do
    user.update!(daily_section_kinds: %w[code_review plan_review])

    expect(described_class.available_kinds(user.reload, exercise).map(&:key)).to include("plan_review", "ambiguity_hunt", "pseudocode_to_code")
  end

  it "offers PR review for an available Ruby/Rails Code Review at every effective rung" do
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
    KindDifficulty::LEVELS.each do |rung|
      user.update!(section_kind_levels: { "code_review" => rung })
      expect(described_class.available_choices(user, exercise)).to include("code_review", "pr_review")
    end
  end

  it "offers Bug Hunt by name for an available Code Review in each language with a trap registry, at every rung" do
    exercise.update!(section_order: %w[pattern], problem_set: { "pattern" => {} })
    BugHuntGotchas::BY_LANGUAGE.each_key do |language|
      exercise.update!(language: language)
      ExerciseSection::CodeReview::RUNG_GUIDANCE.each_key do |rung|
        user.update!(skill_level: rung)
        expect(described_class.available_choices(user, exercise)).to include("code_review", "bug_hunt")
      end
    end

    exercise.update!(problem_set: { "pattern" => {}, "code_review" => {} })
    expect(described_class.available_choices(user, exercise)).not_to include("bug_hunt")
  end

  it "offers each Code Review type at every rung, and multi-file only where a level shows more than one file" do
    exercise.update!(section_order: %w[pattern], problem_set: { "pattern" => {} })
    %w[ruby_rails javascript].each do |language|
      exercise.update!(language: language)
      KindDifficulty::LEVELS.each do |rung|
        user.update!(section_kind_levels: { "code_review" => rung })
        multi = ExerciseSection::CodeReview.multi_file_range?(ExerciseSection::CodeReview.file_range(files: :multi, rung: rung, mode: :application_code))
        choices = described_class.available_choices(user, exercise)
        expect(choices).to include("code_review", "application_code", "test_file", "schema_review")
        expect(choices.include?("multi_file")).to eq(multi)
      end
    end

    exercise.update!(problem_set: { "pattern" => {}, "code_review" => {} })
    expect(described_class.available_choices(user, exercise)).not_to include("application_code", "test_file", "schema_review", "multi_file")
  end

  it "keeps every addition variant key distinct from each other and from every section kind" do
    keys = ExerciseSection.all.flat_map { |kind| kind.addition_variants.map(&:key) }

    expect(keys).to include("application_code", "test_file", "schema_review", "multi_file", "pr_review", "bug_hunt")
    expect(keys.uniq).to eq(keys)
    expect(keys & ExerciseSection.keys).to be_empty
  end

  it "stores each Code Review type against its Code Review row" do
    %w[application_code test_file schema_review multi_file].each do |choice|
      addition = described_class.create!(attributes_for(choice_key: choice).except(:kind))
      expect(addition.reload).to have_attributes(kind: "code_review", requested_variant: choice, choice_key: choice)
      addition.update!(status: "failed")
    end
  end

  it "withholds Bug Hunt when every trap's concept is already in the set" do
    concepts = BugHuntGotchas.concepts("ruby_rails")
    exercise.update!(section_order: %w[pattern], problem_set: { "pattern" => { "concept" => concepts.first } })
    expect(described_class.available_choices(user, exercise)).to include("bug_hunt")

    allow(BugHuntGotchas).to receive(:concepts).with("ruby_rails").and_return([ concepts.first ])
    expect(described_class.available_choices(user, exercise)).to include("code_review")
    expect(described_class.available_choices(user, exercise)).not_to include("bug_hunt")
  end

  it "keeps more trap concepts per language than a set's other sections and the featured concept can exclude" do
    BugHuntGotchas::BY_LANGUAGE.each_key do |language|
      expect(BugHuntGotchas.concepts(language).size).to be > (ExerciseSection::MAX_SECTIONS - 1) + 1
    end
  end

  it "round-trips a Bug Hunt choice through its Code Review row" do
    operation = described_class.new(choice_key: "bug_hunt")
    expect(operation).to have_attributes(kind: "code_review", requested_variant: "bug_hunt", choice_key: "bug_hunt")
    operation.choice_key = "code_review"
    expect(operation).to have_attributes(kind: "code_review", requested_variant: nil, choice_key: "code_review")
  end

  it "maps a named choice back to its declaring kind and keeps an ordinary choice unqualified" do
    variant = ExerciseSection::CodeReview.addition_variant("pr_review")
    expect(variant.key).to eq("pr_review")
    allow(ExerciseSection::CodeReview).to receive(:addition_variants).and_return([])
    allow(ExerciseSection::Pattern).to receive(:addition_variants).and_return([ variant ])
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
