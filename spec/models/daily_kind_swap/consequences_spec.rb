require "rails_helper"

RSpec.describe DailyKindSwap::Consequences do
  def consequences(weights: {}, excluded: [], practice_policy: :active)
    described_class.for(pair: DailyKinds::DEFAULT, place: 0, kind: ExerciseSection::Challenge,
                        preferences: KindPreferences.new(weights: weights, excluded: excluded), practice_policy: practice_policy)
  end

  it "captures the incoming and outgoing kinds and their stored preference facts" do
    expect(consequences).to have_attributes(incoming: ExerciseSection::Challenge, outgoing: ExerciseSection::CodeReview,
                                            weight_direction: nil, incoming_excluded: false, warning_reason: :eligible)
    expect(consequences(weights: { "challenge" => 2.0 }, excluded: %w[challenge]))
      .to have_attributes(weight_direction: :more, incoming_excluded: true)
    expect(consequences(weights: { "challenge" => 0.5 })).to have_attributes(weight_direction: :less)
    expect(consequences(weights: { "challenge" => 1.0 })).to have_attributes(weight_direction: nil)
  end

  it "reports unavailable practice before the outgoing exclusion" do
    expect(consequences(excluded: %w[code_review], practice_policy: :unavailable).warning_reason).to eq(:unavailable)
    expect(consequences(excluded: %w[code_review]).warning_reason).to eq(:excluded)
  end
end
