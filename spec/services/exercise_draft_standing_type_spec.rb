require "rails_helper"

RSpec.describe "Drafting with a standing Code Review type" do
  include AuthHelpers
  include FindingSourceFixtures

  let(:user) { User.create!(email: "standing-draft@example.com", skill_level: "senior", section_kind_variants: { "code_review" => "pr_review" }) }
  let(:reply) { FakeService::EXERCISE_PROBLEM_SET.deep_dup }
  let(:prompt) { Struct.new(:text) { def render(**) = text }.new("rendered prompt") }
  let(:provider) do
    ExerciseDraft::Provider.new(prompt: ->(*, **) { prompt }, generate: ->(*, **, &reader) { reader.call(reply.deep_dup) }, record_suggestion: ->(_) { })
  end

  before do
    allow(ProblemSetIngest).to receive(:call)
      .and_return(double(problem_set: {}, key_notes: [], suggested_concepts: [], unusable_sections: []))
  end

  def offer_only(key, unless_preferred: false)
    kind = ExerciseSection.for(key)
    allow(PracticeSchedule).to receive(:single_turn).and_wrap_original do |original, **options|
      next original.call(**options) if unless_preferred && options[:preferred_kind]

      preferences = options.fetch(:preferences).dup
      allow(preferences).to receive(:offered).with(daily: options.fetch(:daily)).and_return([ kind ])
      original.call(**options.merge(preferences: preferences))
    end
  end

  def draft(context) = ExerciseDraft.call(user, language: "ruby_rails", provider: provider, schedule_context: context)

  def capture(**options) = PracticeGeneration.capture(user, date: Date.current, **options)

  it "plans the automatic format on a day whose kind is not Code Review" do
    offer_only("challenge")

    plan = draft(capture).plan
    expect(plan.kinds).to eq([ ExerciseSection::Challenge ])
    expect(plan).to have_attributes(pr_review_target: nil, variant_resolved: false)
    expect(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).to have_key(plan.code_review_mode)
  end

  it "plans the automatic format for an Add of another kind" do
    plan = draft(capture.merge(requested_kind: "challenge")).plan

    expect(plan.kinds).to eq([ ExerciseSection::Challenge ])
    expect(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).to have_key(plan.code_review_mode)
  end

  it "plans the automatic format when a regenerated day is not Code Review" do
    offer_only("challenge")
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Find the pattern." } })

    plan = draft(capture(replacing: exercise)).plan
    expect(plan.kinds).to eq([ ExerciseSection::Challenge ])
    expect(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).to have_key(plan.code_review_mode)
  end

  it "plans the automatic format when a scheduled finding moves the day off Code Review" do
    response = finding_source_response(user, date: Date.yesterday, kind: "challenge")
    source = FindingSource.for(response, "challenge")
    FindingPractice.create!(source.to_h.slice(*FindingPractice::SOURCE_FIELDS).merge(
      source_response: response, status: "scheduled", scheduled_at: 1.minute.ago))
    offer_only("code_review", unless_preferred: true)
    allow(FindingJudgment).to receive(:current).and_return(nil)

    plan = draft(capture).plan
    expect(plan.kinds).to eq([ ExerciseSection::Challenge ])
    expect(plan.finding_source).to eq(source)
    expect(DailyPlan::CODE_REVIEW_MODE_WEIGHTS).to have_key(plan.code_review_mode)
  end

  it "still plans PR Review on a Code Review day" do
    offer_only("code_review")

    expect(draft(capture).plan).to have_attributes(code_review_mode: :pr_review, code_review_files: :multi)
  end
end
