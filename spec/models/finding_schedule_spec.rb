require "rails_helper"

RSpec.describe DailyPlan, "scheduled findings" do
  include FindingSourceFixtures

  let(:user) { User.create!(email: "finding-plan@example.com", language: "ruby_rails") }
  let(:day) { Date.new(2026, 12, 8) }
  let(:challenge) { source_for("challenge", 3) }
  let(:review) { source_for("code_review", 2) }
  let(:plan_review) { source_for("plan_review", 1) }

  def source_for(kind, offset)
    response = finding_source_response(user, kind: kind, date: day - offset)
    FindingSource.for(response, kind)
  end

  def plan(*sources, language: "ruby_rails", featured: nil, **overrides)
    context = PracticeGeneration.capture(user, date: day).merge(scheduled_findings: sources, **overrides)
    described_class.for(user, language: language, featured_concept: featured, schedule_context: context)
  end

  before do
    allow(WeightedRoll).to receive(:pick).and_call_original
    allow(WeightedRoll).to receive(:pick).with(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).and_return(:application_code)
    allow(WeightedRoll).to receive(:pick).with(RealSource::WEIGHTS).and_return(:toy)
    allow(WeightedRoll).to receive(:pick).with(DailyPlan::CODE_REVIEW_FILE_WEIGHTS).and_return(:single)
    allow(WeightedRoll).to receive(:pick).with(ExerciseSection::CodeReview::PrReview::SELECTION_WEIGHTS).and_return("ordinary")
  end

  it "delivers the oldest eligible target ahead of competing kinds and unrelated concepts while advancing a single starter" do
    result = plan(challenge, review)
    expect(result.kinds).to eq([ ExerciseSection::Challenge ])
    expect(result.finding_source).to eq(challenge)
    expect(result.assignments.fetch("challenge")).to include(concept: challenge.concept, bucket: challenge.bucket)
    expect(result.practice_schedule.fetch("selected_kinds")).to eq([ "challenge" ])
    expect(result.practice_schedule.fetch("sequence")).to be_positive
    expect(result.notes.to_s).not_to include(challenge.finding_text, challenge.answer_quote)
  end

  it "bypasses an older excluded host, mismatched language or hidden featured concept" do
    user.update!(excluded_section_kinds: [ "challenge" ])
    expect(plan(challenge, review).finding_source).to eq(review)
    expect(plan(review, plan_review, language: "javascript").finding_source).to eq(plan_review)
    expect(plan(plan_review, review, featured: plan_review.concept).finding_source).to eq(review)
  end

  it "uses a weekend's automatic Code Review as a finding's simple snippet" do
    expect(plan(review, challenge, date: day.next_occurring(:saturday)).finding_source).to eq(review)
  end

  it "plants a finding in the host format when the automatic roll is a real source, multi-file or PR Review" do
    host = { code_review_mode: :application_code, code_review_source: nil, code_review_files: :single, pr_review_target: nil,
      variant_resolved: true }
    allow(WeightedRoll).to receive(:pick).with(RealSource::WEIGHTS).and_return(:real)
    expect(plan(review, challenge)).to have_attributes(finding_source: review, **host)
    allow(WeightedRoll).to receive(:pick).with(RealSource::WEIGHTS).and_return(:toy)
    allow(WeightedRoll).to receive(:pick).with(DailyPlan::CODE_REVIEW_FILE_WEIGHTS).and_return(:multi)
    expect(plan(review, challenge, kind_rungs: user.kind_rungs.merge("code_review" => "senior"))).to have_attributes(finding_source: review, **host)
    allow(WeightedRoll).to receive(:pick).with(DailyPlan::CODE_REVIEW_FILE_WEIGHTS).and_return(:single)
    allow(WeightedRoll).to receive(:pick).with(ExerciseSection::CodeReview::PrReview::SELECTION_WEIGHTS).and_return("flawed")
    expect(plan(review, challenge, kind_rungs: user.kind_rungs.merge("code_review" => "mid_level"))).to have_attributes(finding_source: review, **host)
  end

  context "when an automatic learner's roll is a test file" do
    let(:rolled) { { code_review_mode: :test_file, code_review_source: nil, code_review_files: :single, pr_review_target: nil, variant_resolved: false } }

    before { allow(WeightedRoll).to receive(:pick).with(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).and_return(:test_file) }

    it "plants the Code Review finding as one application code file with no excerpt" do
      expect(plan(review, challenge)).to have_attributes(kinds: [ ExerciseSection::CodeReview ], finding_source: review,
        code_review_mode: :application_code, code_review_source: nil, code_review_files: :single, pr_review_target: nil, variant_resolved: true)
    end

    it "keeps the rolled format when no finding is due or the finding is planted on another kind" do
      expect(plan).to have_attributes(finding_source: nil, **rolled)
      expect(plan(challenge)).to have_attributes(finding_source: challenge, **rolled.except(:variant_resolved))
    end

    it "keeps the rolled format while a finding today's hosts cannot take waits" do
      expect(plan(review, language: "javascript")).to have_attributes(finding_source: nil, **rolled)
    end

    it "lets an explicit Code Review type in Add win over the finding" do
      expect(plan(review, requested_kind: "code_review", requested_variant: "test_file"))
        .to have_attributes(kinds: [ ExerciseSection::CodeReview ], finding_source: nil, code_review_mode: :test_file, variant_resolved: true)
    end
  end

  it "keeps actual protected adjustments until an assessed eased finding requires normal demand" do
    pending = { kind: challenge.section_key, concept: challenge.concept, bucket: challenge.bucket, mode: "simplified" }
    evidence = { pending: [ pending ], struggle: {}, initial_reviewed_sets: 0 }
    expect(plan(challenge, evidence: evidence).assignments.fetch("challenge")).to include(mode: "simplified")
    result = plan(challenge, evidence: evidence, normal_retry_findings: [ challenge.finding_key ])
    expect(result.finding_source).to eq(challenge)
    expect(result.assignments.fetch("challenge").fetch(:mode)).to be_in(%w[normal normal_retry])
  end

  context "when the accepted finding's reduced concept is also an active drill" do
    before do
      source = challenge
      user.daily_responses.find(source.response_id).finding_practices.create!(
        **source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "scheduled", scheduled_at: 1.hour.ago)
      user.concept_masteries.create!(concept: source.concept, language: source.bucket, tier: :reduced)
      ConceptDrills.start!(user, concept: source.concept, bucket: source.bucket)
    end

    def scheduled_plan(**options)
      context = PracticeGeneration.capture(user, date: day).merge(options)
      described_class.for(user, language: "ruby_rails", schedule_context: context)
    end

    it "keeps simplified demand on the target without crediting a drill opportunity" do
      selected = scheduled_plan
      expect(selected.finding_source).to eq(challenge)
      expect(selected.assignments.fetch("challenge")).to include(mode: "simplified", reason: "reinforcement")
      expect(selected.practice_schedule.dig("continuation", "service", "ruby_rails", "challenge")).to include(
        "last_lane" => "practice", "last_maintenance" => nil)
      expect(selected.notes).not_to include("finding_maintenance")
      expect(user.concept_masteries.drilling.sole).to be_tier_reduced
    end

    it "keeps a normal retry and honours the learner's difficulty lock" do
      retry_plan = scheduled_plan(normal_retry_findings: [ challenge.finding_key ])
      expect(retry_plan.assignments.fetch("challenge")).to include(mode: "normal_retry")

      user.update!(section_kind_levels: { "challenge" => "mid_level" }, locked_section_kinds: [ "challenge" ])
      locked = scheduled_plan
      adjustment = PracticeAdjustment.resolve(assignments: locked.assignments, difficulty: KindDifficulty.for(user),
        rungs: user.kind_rungs.slice("challenge"), reduced: {})
      expect(adjustment.fetch("challenge")).to include(mode: "normal", eased: false, lock_suppressed: true)
    end
  end

  it "keeps same-concept private feedback about another response out of the finding assignment" do
    pending = { kind: challenge.section_key, concept: challenge.concept, bucket: challenge.bucket, mode: "support",
      source_response_id: 927, gap: "Unrelated prose about this concept from another response." }
    result = plan(challenge, evidence: { pending: [ pending ], struggle: {}, initial_reviewed_sets: 0 })
    assigned = result.assignments.fetch(challenge.section_key)
    expect(assigned).to include(mode: "support", concept: challenge.concept)
    expect(assigned).not_to include(:gap, :source_response_id)
  end

  it "preserves an owed maintenance turn on the target host and then grants the next opportunity" do
    first = plan(challenge)
    user.concept_masteries.create!(concept: "memoization", language: "ruby_rails", tier: :standard, mastered_at: 1.month.ago,
      retention_interval_days: 7, next_retention_check_on: 10.days.ago.to_date)
    next_set = plan(challenge, note: first.practice_schedule)

    expect(next_set.kinds).to eq([ ExerciseSection::Challenge ])
    expect(next_set.finding_source).to be_nil
    expect(next_set.notes.fetch("finding_maintenance")).to eq(challenge.finding_key)
    expect(next_set.assignments.fetch(challenge.section_key)).to include(reason: "retention")
    served = plan(challenge, note: next_set.practice_schedule, served_finding_maintenance: [ challenge.finding_key ])

    expect(served.finding_source).to eq(challenge)
    expect(served.notes).not_to include("finding_maintenance")
    expect(served.practice_schedule.fetch("sequence")).to eq(first.practice_schedule.fetch("sequence") + 2)
  end

  it "plants a compatible automatic roll's finding in that same format, with no PR Review roll to undo it" do
    rungs = user.kind_rungs.merge("code_review" => "mid_level")
    expect(WeightedRoll).not_to receive(:pick).with(ExerciseSection::CodeReview::PrReview::SELECTION_WEIGHTS)
    result = plan(review, kind_rungs: rungs)
    shipped = result.select_delivery_variant(language: "ruby_rails", kind_rungs: rungs)
    expect(shipped).to have_attributes(finding_source: review, code_review_mode: :application_code, code_review_source: nil,
      code_review_files: :single, pr_review_target: nil, variant_resolved: true)
  end

  it "never redirects a requested addition or an existing replacement" do
    original = plan(review)
    add = plan(challenge, requested_kind: "plan_review")
    replacement = plan(challenge, replacing_id: 1, note: original.practice_schedule)
    expect(add.kinds).to eq([ ExerciseSection::PlanReview ])
    expect(replacement.kinds).to eq(original.kinds)
    expect([ add.finding_source, replacement.finding_source ]).to all(be_nil)
  end

  it "allows one genuinely owed maintenance assignment on another host before the finding" do
    target = challenge
    seed = plan(review).practice_schedule
    seed["continuation"]["kind_service"]["ruby_rails"] = ExerciseSection.keys.index_with { seed.fetch("sequence") }.merge("code_review" => 0)
    seed["continuation"]["service"]["ruby_rails"]["code_review"]["last_lane"] = "practice"
    user.concept_masteries.create!(concept: "n_plus_one", language: "ruby_rails", tier: :standard, mastered_at: 1.month.ago,
      retention_interval_days: 7, next_retention_check_on: 10.days.ago.to_date)
    first = plan(target, note: seed)
    expect(first.finding_source).to be_nil
    expect(first.notes.fetch("finding_maintenance")).to eq(target.finding_key)
    expect(first.assignments.fetch("code_review")).to include(reason: "retention")
    second = plan(target, note: seed, served_finding_maintenance: [ target.finding_key ])
    expect(second.finding_source).to eq(target)
    expect(second.notes).not_to include("finding_maintenance")
  end
  context "when Code Review owes a maintenance turn as its finding comes due" do
    def owing_code_review
      seed = plan.practice_schedule
      seed["continuation"]["kind_service"]["ruby_rails"] = ExerciseSection.keys.index_with { seed.fetch("sequence") }.merge("pattern" => 0)
      seed["continuation"]["service"]["ruby_rails"] = { "code_review" => { "last_lane" => "practice", "last_maintenance" => nil, "concepts" => [] } }
      seed
    end

    def due_check(concept)
      user.concept_masteries.create!(concept: concept, language: "ruby_rails", tier: :standard, mastered_at: 1.month.ago,
        retention_interval_days: 7, next_retention_check_on: 10.days.ago.to_date)
    end

    %w[test_file pr_review].each do |type|
      it "serves the maintenance turn in a standing #{type} and plants the finding in the host format afterwards" do
        user.update!(skill_level: "senior", section_kind_variants: { "code_review" => type })
        due_check("memoization")
        seed = owing_code_review

        kept = plan(review, note: seed)
        expect(kept.finding_source).to be_nil
        expect(kept.finding_maintenance).to eq(review.finding_key)
        expect(kept.assignments.fetch("code_review")).to include(reason: "retention", concept: "memoization")
        expect(kept).to have_attributes(code_review_mode: type.to_sym, variant_resolved: true)

        planted = plan(review, note: seed, served_finding_maintenance: [ review.finding_key ])
        expect(planted.finding_source).to eq(review)
        expect(planted).to have_attributes(code_review_mode: :application_code, code_review_files: :single, code_review_source: nil)
      end
    end

    it "keeps a standing schema review for a maintenance turn its data-modeling hosts can serve" do
      user.update!(section_kind_variants: { "code_review" => "schema_review" })
      due_check("missing_index")

      kept = plan(review, note: owing_code_review)
      expect(kept.finding_source).to be_nil
      expect(kept.finding_maintenance).to eq(review.finding_key)
      expect(kept.assignments.fetch("code_review")).to include(reason: "retention", concept: "missing_index")
      expect(kept).to have_attributes(code_review_mode: :schema_review, variant_resolved: true)
    end

    it "plants the finding when the standing schema review cannot serve the owed check" do
      user.update!(section_kind_variants: { "code_review" => "schema_review" })
      due_check("memoization")

      planted = plan(review, note: owing_code_review)
      expect(planted.finding_source).to eq(review)
      expect(planted.finding_maintenance).to be_nil
      expect(planted.assignments.fetch("code_review")).to include(concept: review.concept)
      expect(planted).to have_attributes(code_review_mode: :application_code, code_review_files: :single)
    end

    it "gives an automatic learner the maintenance turn in the day's roll, as before" do
      due_check("memoization")

      kept = plan(review, note: owing_code_review)
      expect(kept.finding_source).to be_nil
      expect(kept.finding_maintenance).to eq(review.finding_key)
      expect(kept.assignments.fetch("code_review")).to include(reason: "retention", concept: "memoization")
      expect(kept).to have_attributes(code_review_mode: :application_code, code_review_files: :single)
    end

    it "serves the maintenance turn in an automatic learner's incompatible roll and plants the finding afterwards" do
      allow(WeightedRoll).to receive(:pick).with(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).and_return(:test_file)
      due_check("memoization")
      seed = owing_code_review

      kept = plan(review, note: seed)
      expect(kept).to have_attributes(finding_source: nil, finding_maintenance: review.finding_key, code_review_mode: :test_file,
        code_review_files: :single, pr_review_target: nil, variant_resolved: false)
      expect(kept.assignments.fetch("code_review")).to include(reason: "retention", concept: "memoization")

      planted = plan(review, note: seed, served_finding_maintenance: [ review.finding_key ])
      expect(planted).to have_attributes(finding_source: review, code_review_mode: :application_code, variant_resolved: true)
    end
  end
end
