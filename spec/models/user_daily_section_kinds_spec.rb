require "rails_helper"

RSpec.describe User, "daily section kinds" do
  let(:user) { User.create!(email: "daily-kinds@example.com") }

  it "saves a full pair and the empty default" do
    expect(user.update(daily_section_kinds: %w[architecture code_review])).to be(true)
    expect(user.update(daily_section_kinds: [])).to be(true)
  end

  it "refuses each invalid shape on daily_section_kinds" do
    [ %w[pattern], %w[pattern pattern], %w[pattern retired_kind], "pattern" ].each do |shape|
      user.daily_section_kinds = shape

      expect(user).not_to be_valid
      expect(user.errors[:daily_section_kinds]).to be_present, "expected #{shape.inspect} to be refused"
    end
  end

  it "saves a pair of two fourth kinds" do
    expect(user.update(daily_section_kinds: %w[plan_review ambiguity_hunt])).to be(true)
  end

  it "saves a pair or an exclusion change that leaves every kind in an optional group skipped" do
    user.update!(excluded_section_kinds: %w[architecture security_review challenge])
    expect(user.update(daily_section_kinds: %w[parsons_problem code_review])).to be(true)

    user.update!(daily_section_kinds: [], excluded_section_kinds: [])
    user.update!(daily_section_kinds: %w[parsons_problem code_review])
    expect(user.update(excluded_section_kinds: %w[architecture security_review challenge])).to be(true)
  end

  it "keeps a daily kind out of the kinds a weight or exclusion may name" do
    user.update!(daily_section_kinds: %w[challenge code_review])

    expect(ExerciseSection.rotatable(daily: user.section_kind_settings.daily).map(&:key)).not_to include("challenge")
    expect(user.update(section_kind_weights: { "challenge" => 2.0 })).to be(false)
    expect(user.update(section_kind_weights: { "architecture" => 2.0 })).to be(true)
  end

  it "keeps a weight and an exclusion stored on a kind before it became daily, and checks only new entries" do
    user.update!(section_kind_weights: { "challenge" => 2.0 }, excluded_section_kinds: %w[parsons_problem])
    user.update!(daily_section_kinds: %w[challenge parsons_problem])

    expect(user.update(section_kind_weights: { "challenge" => 2.0, "architecture" => 0.5 })).to be(true)
    expect(user.update(excluded_section_kinds: %w[parsons_problem security_review])).to be(true)
    expect(user.update(section_kind_weights: { "challenge" => 4.0, "architecture" => 0.5 })).to be(false)
    expect(user.reload.section_kind_weights).to eq("challenge" => 2.0, "architecture" => 0.5)
  end

  it "merges the stored entries for controls Setup does not render back into an Exercise mix save" do
    user.update!(section_kind_weights: { "challenge" => 2.0 }, excluded_section_kinds: %w[parsons_problem])
    user.update!(daily_section_kinds: %w[challenge parsons_problem])

    attrs = user.section_kind_settings.keep_unrendered(section_kind_weights: { "architecture" => 0.5 }, excluded_section_kinds: [])

    expect(attrs).to eq(section_kind_weights: { "challenge" => 2.0, "architecture" => 0.5 },
                        excluded_section_kinds: %w[parsons_problem])
    expect(user.section_kind_settings.keep_unrendered(name: "Kept")).to eq(name: "Kept")
  end

  it "drops a retired kind's stored entries instead of carrying them into the next save" do
    user.update_columns(section_kind_weights: { "retired_kind" => 2.0 }, excluded_section_kinds: %w[retired_kind],
                        section_kind_levels: { "retired_kind" => "senior" }, locked_section_kinds: %w[retired_kind])

    attrs = user.section_kind_settings.keep_unrendered(section_kind_weights: {}, excluded_section_kinds: [],
                                                       section_kind_levels: {}, locked_section_kinds: [])

    expect(attrs).to eq(section_kind_weights: {}, excluded_section_kinds: [], section_kind_levels: {}, locked_section_kinds: [])
  end
end
