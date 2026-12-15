require "rails_helper"

RSpec.describe DailyKindsHelper, type: :helper do
  def kind(key) = ExerciseSection.find(key)

  def consequences(kind_key, place: 0, pair: DailyKinds::DEFAULT, weights: {}, excluded: [], practice_policy: :active)
    facts = DailyKindSwap::Consequences.for(pair: pair, place: place, kind: kind(kind_key),
                                              preferences: KindPreferences.new(weights: weights, excluded: excluded), practice_policy: practice_policy)
    helper.daily_kind_consequences(facts)
  end

  def t(key, **values) = I18n.t("daily_kinds.picker.consequences.#{key}", **values)

  describe "sentences for the incoming kind" do
    it "says nothing about the other fourths, which keep rotating beside a daily fourth" do
      pair = [ ExerciseSection::CodeReview, ExerciseSection::PlanReview ]

      expect(consequences("plan_review").sentences).to be_empty
      expect(consequences("ambiguity_hunt", place: 0, pair: pair).sentences).to be_empty
    end

    it "never promises that two regular preferences share a concept in one session" do
      expect(consequences("architecture").sentences.join).not_to include("same day", "same idea")
    end

    it "names a stored weight as more or less often, and stays quiet at the default" do
      expect(consequences("challenge", weights: { "challenge" => 2.0 }).sentences).to include(t(:weight_more, kind: "Coding Challenge"))
      expect(consequences("challenge", weights: { "challenge" => 0.5 }).sentences).to include(t(:weight_less, kind: "Coding Challenge"))
      expect(consequences("challenge", weights: { "challenge" => 1.0 }).sentences.join).not_to include("Exercise mix")
    end

    %i[active].each do |policy|
      it "explains that Skip does not remove a regular choice under #{policy} practice without promising every set" do
        sentences = consequences("challenge", excluded: %w[challenge], practice_policy: policy).sentences

        expect(sentences).to include(t(:excluded_incoming, kind: "Coding Challenge"))
        expect(sentences.join).to include("Skip does not remove it from your regular sections.")
        expect(sentences.join).not_to include("every set")
      end
    end
  end

  describe "the warning about the outgoing kind" do
    it "does not promise automatic workload growth or additive coverage" do
      warning = consequences("pattern").warning.join

      expect(warning).not_to include("sets grow", "every day", "weeks", "extra section")
      expect(warning).not_to include("Your two daily sections are also what decides")
    end

    %i[active].each do |policy|
      it "describes future recommendation eligibility under #{policy} practice" do
        expect(consequences("challenge", practice_policy: policy).warning)
          .to eq([ I18n.t("protected_practice.daily_kinds.outgoing", outgoing: "Code Review") ])
      end
    end

    it "reports unavailable practice rules instead of predicting eligibility" do
      expect(consequences("challenge", practice_policy: :unavailable).warning)
        .to eq([ I18n.t("protected_practice.unavailable") ])
    end

    it "names the stored exclusion of an outgoing kind" do
      pair     = [ kind("challenge"), kind("design_comparison") ]
      expected = [ t(:outgoing_excluded, outgoing: "Coding Challenge") ]

      expect(consequences("code_review", pair: pair, excluded: %w[challenge]).warning).to eq(expected)
    end

    it "warns when a singleton kind has a stored exclusion" do
      expect(consequences("challenge", excluded: %w[code_review]).warning)
        .to eq([ t(:outgoing_excluded, outgoing: "Code Review") ])
    end

    {
      "a fourth replaced by a fourth beside a fourth" => [ %w[plan_review ambiguity_hunt], 0, "pseudocode_to_code" ],
      "a fourth replaced by a fourth beside another kind" => [ %w[code_review plan_review], 1, "ambiguity_hunt" ],
      "a fourth replaced by another kind beside a fourth" => [ %w[plan_review ambiguity_hunt], 0, "code_review" ],
      "a fourth replaced by another kind beside another kind" => [ %w[code_review plan_review], 1, "challenge" ],
      "another kind replaced by a fourth beside a fourth" => [ %w[code_review plan_review], 0, "ambiguity_hunt" ],
      "another kind replaced by a fourth beside another kind" => [ %w[code_review design_comparison], 0, "plan_review" ]
    }.each do |label, (keys, place, incoming)|
      it "keeps the outgoing kind eligible for #{label}" do
        pair     = keys.map { |key| kind(key) }
        outgoing = I18n.t("sections.#{keys[place]}.name")

        expect(consequences(incoming, place: place, pair: pair).warning)
          .to eq([ I18n.t("protected_practice.daily_kinds.outgoing", outgoing: outgoing) ])
      end
    end
  end

  def outcome(status: :saved, reason: nil, generation_paused: false, offer_today: false)
    DailyKindSwap::Outcome.new(status: status, reason: reason, generation_paused: generation_paused,
                               offer_today: offer_today, daily_kinds: %w[code_review pattern], version: 1)
  end

  it "renders captured saved and paused facts without reading a user" do
    expect(helper.daily_kind_swap_message(outcome)).to eq("Saved. This starts with your next set.")
    expect(helper.daily_kind_swap_message(outcome(generation_paused: true)))
      .to eq(I18n.t("daily_kinds.swap.saved_paused"))
  end

  it "renders refusal reasons and keeps the offer a string or nil" do
    %i[invalid_place unknown_kind stale unchanged already_daily invalid].each do |reason|
      expect(helper.daily_kind_swap_message(outcome(status: :refused, reason: reason)))
        .to eq(I18n.t("daily_kinds.swap.refused.#{reason}"))
    end
    expect(helper.daily_kind_swap_offer(outcome)).to be_nil
    expect(helper.daily_kind_swap_offer(outcome(offer_today: true))).to eq(I18n.t("daily_kinds.swap.want_it_today"))
  end

  it "localizes semantic marks in their existing order" do
    option = DailyKindSwap::Picker::Option.new(kind: kind("code_review"), state: :disabled,
                                               consequences: nil, marks: %i[today already_daily])
    expect(helper.daily_kind_option_marks(option)).to eq([ "In today's set", "Already regular" ])
    expect(helper.daily_kind_option_marks(option.with(marks: %i[now regular])))
      .to eq([ "Now", "Regular preference" ])
  end

  it "renders the next-set and changed-kind lines from picker facts" do
    picker = instance_double(DailyKindSwap::Picker, generation_paused: false,
                             card_shows_current?: true, current: kind("challenge"))
    expect(helper.daily_kind_next_set_line(picker)).to eq(I18n.t("daily_kinds.picker.next_set"))
    expect(helper.daily_kind_next_kind_line(picker)).to be_nil
    allow(picker).to receive_messages(generation_paused: true, card_shows_current?: false)
    expect(helper.daily_kind_next_set_line(picker)).to eq(I18n.t("daily_kinds.picker.next_set_paused"))
    expect(helper.daily_kind_next_kind_line(picker)).to eq("Coding Challenge is now one of your regular preferences.")
  end
end
