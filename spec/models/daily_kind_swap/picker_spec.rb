require "rails_helper"

RSpec.describe DailyKindSwap::Picker do
  include AuthHelpers

  let(:user) { create_fake_provider_user }

  def exercise(problem_set: { "code_review" => { "q" => 1 }, "design_comparison" => { "q" => 1 }, "pattern" => { "q" => 1 } },
               daily: %w[code_review design_comparison], size: 3)
    @exercise ||= DailyExercise.create!(user: user, date: Date.current, language: "ruby_rails", generated_at: Time.current,
                                        problem_set: problem_set, plan_notes: { "daily_kinds" => daily, "size" => size })
  end

  def pickers(response: nil) = described_class.for_day(user.reload, exercise: @exercise || exercise, response: response)

  def option(picker, key) = picker.options.find { |option| option.kind.key == key }

  describe ".for_day" do
    it "gives each delivered daily card its place's picker, keyed by the card's kind" do
      result = pickers

      expect(result.keys).to eq(%w[code_review design_comparison])
      expect(result.transform_values(&:place)).to eq("code_review" => 0, "design_comparison" => 1)
    end

    it "gives a judge-dropped daily section no control, and never moves one onto another card" do
      exercise(problem_set: { "code_review" => { "q" => 1 }, "pattern" => { "q" => 1 } })

      expect(pickers.keys).to eq(%w[code_review])
    end

    it "matches cards to the row's recorded pair, and reads the place's kind from the user's pair" do
      user.update!(daily_section_kinds: %w[code_review architecture])
      exercise

      expect(pickers["design_comparison"].current).to eq(ExerciseSection::Architecture)
    end

    it "gives a chosen extra section's card no control, since Setup's Daily sections setting chooses it" do
      user.update!(daily_section_count: 3, daily_section_kinds: %w[code_review design_comparison pattern])
      exercise(daily: %w[code_review design_comparison pattern])

      expect(pickers.keys).to eq(%w[code_review design_comparison])
    end

    it "reads a place's kind from the stored pair under a setting of 1, so the hidden place still has one" do
      user.update!(daily_section_count: 1, daily_section_kinds: %w[design_comparison code_review])
      exercise

      expect(pickers.transform_values(&:current))
        .to eq("code_review" => ExerciseSection::DesignComparison, "design_comparison" => ExerciseSection::CodeReview)
    end

    it "gives no pickers without a set" do
      expect(described_class.for_day(user, exercise: nil, response: nil)).to eq({})
    end
  end

  describe "the first-time hint" do
    it "shows on the first daily card only, for an account with no swaps and few submitted days" do
      expect(pickers.transform_values(&:hint?)).to eq("code_review" => true, "design_comparison" => false)
    end

    it "is gone once the account has swapped, or on a submitted set" do
      user.daily_kind_swap_events.create!(place: 0, from_kind: "code_review", to_kind: "pattern", today_section: "no_set")
      expect(pickers.values.map(&:hint?)).to all(be(false))

      user.daily_kind_swap_events.delete_all
      response = DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current)
      expect(pickers(response: response).values.map(&:hint?)).to all(be(false))
    end

    it "is gone after enough submitted days" do
      described_class::HINT_UNTIL_SUBMITTED_DAYS.times do |n|
        day = DailyExercise.create!(user: user, date: Date.current - (n + 1), language: "ruby_rails", generated_at: Time.current,
                                    problem_set: { "code_review" => { "q" => 1 } })
        DailyResponse.create!(user: user, daily_exercise: day, date: day.date, submitted_at: Time.current)
      end

      expect(pickers.values.map(&:hint?)).to all(be(false))
    end
  end

  describe "options" do
    it "marks the current kind, disables the other daily kind and offers the rest" do
      picker = pickers["code_review"]

      expect(option(picker, "code_review")).to have_attributes(state: :now, consequences: nil)
      expect(option(picker, "design_comparison")).to have_attributes(state: :disabled, note: nil, marks: [ "Already regular" ])
      expect(picker.accent_mark?(option(picker, "code_review"))).to be(true)
      expect(picker.accent_mark?(option(picker, "design_comparison"))).to be(false)
      expect(option(picker, "challenge").state).to eq(:available)
      expect(option(picker, "challenge").consequences).to be_a(DailyKindSwap::Consequences::Result)
      expect(picker.options.map { |option| option.kind.key }).to eq(ExerciseSection.keys)
    end

    it "disables the other fourths while a fourth is the other daily kind, naming all three" do
      user.update!(daily_section_kinds: %w[code_review plan_review])
      picker = pickers["code_review"]

      expect(option(picker, "ambiguity_hunt")).to have_attributes(
        state: :disabled, note: "Only one of Plan Review, Ambiguity Hunt and Pseudocode to Code can be a daily section."
      )
    end

    it "disables a kind whose swap would leave a group with nothing to rotate, saying which kinds are off" do
      user.update!(excluded_section_kinds: %w[security_review challenge parsons_problem])
      picker = pickers["code_review"]

      expect(option(picker, "architecture").state).to eq(:disabled)
      expect(option(picker, "architecture").note).to include("Coding Challenge").and include("Security Review")
    end

    it "describes future recommendation eligibility even on a historical two-section set" do
      stub_const("PracticePolicyMode::INITIATE_PRACTICE_POLICY", false)
      exercise(size: 2)

      expect(option(pickers["code_review"], "challenge").consequences.warning)
        .to eq([ I18n.t("protected_practice.daily_kinds.outgoing", outgoing: "Code Review") ])
    end

    it "does not promise automatic workload growth on an available swap" do
      stub_const("PracticePolicyMode::INITIATE_PRACTICE_POLICY", false)
      exercise(size: 2)
      candidate = option(pickers["code_review"], "pattern")
      expect(candidate).to be_available
      expect(candidate.consequences.warning.join).not_to include("sets grow", "every day", "weeks")
      expect(candidate.consequences.warning.join).not_to include("Your two daily sections are also what decides")
    end

    it "describes eligible variety without additive coverage under the active default" do
      exercise(size: 2)
      candidate = option(pickers["code_review"], "pattern")
      expect(candidate).to be_available
      expect(candidate.consequences.warning).to eq([
        I18n.t("protected_practice.daily_kinds.outgoing", outgoing: "Code Review")
      ])
      expect(candidate.consequences.warning.join).not_to include("extra section", "weeks")
    end
  end

  describe "a card whose recorded kind differs from the stored one" do
    before do
      exercise
      user.update!(daily_section_kinds: %w[challenge design_comparison])
    end

    it "keeps the card's kind for the trigger and says what the next set uses here" do
      picker = pickers["code_review"]

      expect(picker.card_kind).to eq(ExerciseSection::CodeReview)
      expect(picker.next_kind_line).to eq("Coding Challenge is now one of your regular preferences.")
      expect(option(picker, "challenge")).to have_attributes(state: :now, marks: [ "Regular preference" ])
      expect(option(picker, "code_review")).to have_attributes(state: :available, marks: [ "In today's set" ])
      expect(option(picker, "design_comparison")).to have_attributes(state: :disabled, marks: [ "Already regular" ])
      expect(picker.options.select { |option| picker.accent_mark?(option) }).to eq([])
    end

    it "keeps both badges when the card's own kind is now the other place's stored kind" do
      user.update!(daily_section_kinds: %w[challenge code_review])
      picker = pickers["code_review"]

      expect(option(picker, "code_review")).to have_attributes(state: :disabled, note: nil,
                                                               marks: [ "In today's set", "Already regular" ])
    end

    it "marks only Now and the other daily kind, and adds no line, when the card and the stored pair agree" do
      picker = pickers["design_comparison"]

      expect(picker.next_kind_line).to be_nil
      expect(option(picker, "design_comparison").marks).to eq([ "Now" ])
      expect(picker.options.flat_map(&:marks)).to eq([ "Now", "Already regular" ])
      expect(picker.options.select { |option| picker.accent_mark?(option) }.map { |option| option.kind.key }).to eq([ "design_comparison" ])
    end
  end

  [ nil, *User::DAILY_SECTION_COUNTS ].each do |count|
    it "ignores historical count #{count.inspect} in future recommendation warnings" do
      user.update!(daily_section_count: count)
      exercise(size: 2)
      @exercise.update!(plan_notes: @exercise.plan_notes.merge("brake" => true))

      expect(option(pickers["code_review"], "challenge").consequences.warning)
        .to eq([ I18n.t("protected_practice.daily_kinds.outgoing", outgoing: "Code Review") ])
    end
  end

  [ [], %w[architecture code_review], %w[pattern pattern], %w[retired code_review], %w[plan_review ambiguity_hunt],
    %w[challenge plan_review security_review parsons_problem], "code_review" ].each do |stored|
    it "finds the place's own kind unchanged and offers every kind for stored kinds #{stored.inspect}" do
      user.update_column(:daily_section_kinds, stored)
      pair = DailyKinds.pair(user.reload)

      DailyKinds::COUNT.times do |place|
        expect(DailyKindSwap.refusal(user, place: place, kind: pair[place].key)).to eq(:unchanged)
        picker = described_class.new(user, place: place, exercise: exercise)
        expect(picker.options.map { |option| option.kind.key }).to eq(ExerciseSection.all.map(&:key))
        expect(picker.options.select(&:now?).map { |option| option.kind.key }).to eq([ pair[place].key ])
      end
    end
  end

  it "adds the paused sentence to the next-set line while generation is paused" do
    expect(pickers["code_review"].next_set_line).to eq(I18n.t("daily_kinds.picker.next_set"))

    user.update!(paused_generation_at: Time.current)
    expect(pickers["code_review"].next_set_line).to eq(I18n.t("daily_kinds.picker.next_set_paused"))
  end
end
