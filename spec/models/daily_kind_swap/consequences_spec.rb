require "rails_helper"

RSpec.describe DailyKindSwap::Consequences do
  def kind(key) = ExerciseSection.find(key)

  def consequences(kind_key, place: 0, pair: DailyKinds::DEFAULT, weights: {}, excluded: [], practice_policy: :active)
    described_class.for(pair: pair, place: place, kind: kind(kind_key),
                        preferences: KindPreferences.new(weights: weights, excluded: excluded), practice_policy: practice_policy)
  end

  def t(key, **values) = I18n.t("daily_kinds.picker.consequences.#{key}", **values)

  describe "sentences for the incoming kind" do
    it "names the two siblings a daily fourth keeps out of rotation" do
      expect(consequences("plan_review").sentences)
        .to include(t(:fourth_siblings, count: 2, siblings: "Ambiguity Hunt and Pseudocode to Code", kind: "Plan Review"))
    end

    it "leaves a fourth that stays regular out of the siblings it names" do
      pair = [ ExerciseSection::CodeReview, ExerciseSection::PlanReview ]

      expect(consequences("ambiguity_hunt", place: 0, pair: pair).sentences)
        .to include("Pseudocode to Code stays outside the recommendation pool while Ambiguity Hunt is a regular preference. Swap it in to get it back.")
        .and include(t(:fourth_siblings, count: 1, siblings: "Pseudocode to Code", kind: "Ambiguity Hunt"))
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
      "a fourth replaced by a fourth beside a fourth" => [ %w[plan_review ambiguity_hunt], 0, "pseudocode_to_code", true ],
      "a fourth replaced by a fourth beside another kind" => [ %w[code_review plan_review], 1, "ambiguity_hunt", true ],
      "a fourth replaced by another kind beside a fourth" => [ %w[plan_review ambiguity_hunt], 0, "code_review", true ],
      "a fourth replaced by another kind beside another kind" => [ %w[code_review plan_review], 1, "challenge", false ],
      "another kind replaced by a fourth beside a fourth" => [ %w[code_review plan_review], 0, "ambiguity_hunt", false ],
      "another kind replaced by a fourth beside another kind" => [ %w[code_review design_comparison], 0, "plan_review", false ],
      "another kind replaced by another kind beside a fourth" => [ %w[code_review plan_review], 0, "challenge", false ],
      "another kind replaced by another kind beside another kind" => [ %w[code_review design_comparison], 0, "challenge", false ]
    }.each do |label, (keys, place, incoming, outside)|
      it "matches the proposed pair's pool for #{label}" do
        pair     = keys.map { |key| kind(key) }
        outgoing = I18n.t("sections.#{keys[place]}.name")
        expected = outside ? t(:outgoing_outside_pool, outgoing: outgoing) : I18n.t("protected_practice.daily_kinds.outgoing", outgoing: outgoing)

        expect(consequences(incoming, place: place, pair: pair).warning).to eq([ expected ])
      end
    end
  end
end
