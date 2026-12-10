require "rails_helper"

RSpec.describe DailyPlan, "concepts for an additional exercise" do
  let(:user) { User.create!(email: "addition-concepts@example.com", language: "ruby_rails") }

  around { |example| travel_to(Time.zone.local(2026, 11, 26, 12)) { example.run } }

  it "refuses to plan a named request when its kind no longer declares that variant" do
    user.update!(skill_level: "mid_level")
    context = PracticeGeneration.capture(user, date: Date.current).merge(requested_kind: "code_review", requested_variant: "pr_review")
    allow(ExerciseSection::CodeReview).to receive(:addition_variants).and_return([])

    expect { described_class.for(user, language: "ruby_rails", schedule_context: context) }
      .to raise_error(ArgumentError, /requested variant/)
  end

  it "assigns a due Code Review concept to a requested PR Review on a weekend" do
    user.update!(skill_level: "mid_level")
    due = user.concept_masteries.create!(concept: "n_plus_one", language: "ruby_rails", tier: :standard,
      mastered_at: 1.month.ago, retention_interval_days: 7, next_retention_check_on: Date.yesterday)
    context = PracticeGeneration.capture(user, date: Date.current.next_occurring(:saturday)).merge(
      requested_kind: "code_review", requested_variant: "pr_review")
    ordinary = described_class.for(user, language: "ruby_rails", schedule_context: context.except(:requested_variant))
    expect(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).to have_key(ordinary.code_review_mode)

    plan = described_class.for(user, language: "ruby_rails", schedule_context: context)
    delivered = plan.select_delivery_variant(language: "ruby_rails", kind_rungs: context.fetch(:kind_rungs))

    expect(delivered.kinds).to eq([ ExerciseSection::CodeReview ])
    expect(delivered).to have_attributes(code_review_mode: :pr_review, code_review_source: nil, code_review_files: :multi, code_review_gotcha: nil)
    expect(%w[acceptable flawed]).to include(delivered.pr_review_target)
    expect(delivered.select_delivery_variant(language: "ruby_rails", kind_rungs: context.fetch(:kind_rungs))).to equal(delivered)
    expect(delivered.assignments.fetch("code_review")).to include(concept: due.concept, reason: "retention")
  end

  %w[application_code test_file schema_review].each do |mode|
    it "keeps a requested #{mode} review as one file of that type, never turning it into PR Review" do
      user.update!(skill_level: "mid_level")
      allow(WeightedRoll).to receive(:pick).and_call_original
      allow(WeightedRoll).to receive(:pick).with(ExerciseSection::CodeReview::PrReview::SELECTION_WEIGHTS).and_return("flawed")
      context = PracticeGeneration.capture(user, date: Date.current).merge(requested_kind: "code_review", requested_variant: mode)

      plan = described_class.for(user, language: "ruby_rails", schedule_context: context)
      delivered = plan.select_delivery_variant(language: "ruby_rails", kind_rungs: context.fetch(:kind_rungs))

      expect(delivered).to have_attributes(code_review_mode: mode.to_sym, code_review_files: :single, pr_review_target: nil,
        code_review_gotcha: nil, variant_resolved: true)
      expect(delivered.kinds).to eq([ ExerciseSection::CodeReview ])
    end
  end

  it "plans a requested multi-file review with files, an ordinary mode and no excerpt" do
    user.update!(skill_level: "senior")
    context = PracticeGeneration.capture(user, date: Date.current).merge(requested_kind: "code_review", requested_variant: "multi_file")

    plan = described_class.for(user, language: "ruby_rails", schedule_context: context)
      .select_delivery_variant(language: "ruby_rails", kind_rungs: context.fetch(:kind_rungs))

    expect(plan).to have_attributes(code_review_files: :multi, code_review_source: nil, pr_review_target: nil, variant_resolved: true)
    expect(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).to have_key(plan.code_review_mode)
  end

  { "weekday" => Date.new(2026, 11, 26), "Saturday" => Date.new(2026, 11, 28) }.each do |day, date|
    it "plans a requested Bug Hunt on a #{day} with a fresh trap and no assigned concept" do
      taken = BugHuntGotchas.for_language("ruby_rails").first.concept
      user.concept_masteries.create!(concept: "n_plus_one", language: "ruby_rails", tier: :standard,
        mastered_at: 1.month.ago, retention_interval_days: 7, next_retention_check_on: Date.yesterday)
      context = PracticeGeneration.capture(user, date: date).merge(
        requested_kind: "code_review", requested_variant: "bug_hunt", existing_concepts: [ taken ])

      plan = described_class.for(user, language: "ruby_rails", schedule_context: context)
        .select_delivery_variant(language: "ruby_rails", kind_rungs: context.fetch(:kind_rungs))

      expect(plan.kinds).to eq([ ExerciseSection::CodeReview ])
      expect(plan).to have_attributes(code_review_mode: :bug_hunt, code_review_source: nil, code_review_files: :single, pr_review_target: nil)
      expect(plan.code_review_gotcha).to be_present
      expect(plan.code_review_gotcha.concept).not_to eq(taken)
      expect(plan.assignments).not_to have_key("code_review")
      expect(plan.notes).to include("bug_hunt" => plan.code_review_gotcha.id)
    end

    it "makes a plain Code Review Add on a #{day} an ordinary roll with no trap" do
      context = PracticeGeneration.capture(user, date: date).merge(requested_kind: "code_review")

      plan = described_class.for(user, language: "ruby_rails", schedule_context: context)

      expect(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).to have_key(plan.code_review_mode)
      expect(plan.code_review_gotcha).to be_nil
    end
  end

  it "keeps a due concept eligible for the requested host even when today's first exercise contains it" do
    concept = "memoization"
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "code_review" => { "concept" => concept } }, section_order: %w[code_review])
    due = user.concept_masteries.create!(concept: concept, language: "ruby_rails", tier: :standard,
      mastered_at: 1.month.ago, retention_interval_days: 7, next_retention_check_on: Date.yesterday)
    context = PracticeGeneration.capture(user, date: Date.current).merge(requested_kind: "pattern", existing_concepts: [ concept ])

    plan = described_class.for(user, language: "ruby_rails", schedule_context: context)

    expect(plan.kinds).to eq([ ExerciseSection::Pattern ])
    expect(plan.assignments.fetch("pattern")).to include(concept: concept, reason: "retention")
    expect(plan.due_checks).to eq([ due ])
    expect(due.reload.next_retention_check_on).to eq(Date.yesterday)
  end
end
