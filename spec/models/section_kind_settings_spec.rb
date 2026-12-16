require "rails_helper"

RSpec.describe SectionKindSettings do
  def settings(stored: {}, **values)
    defaults = { section_kind_weights: {}, excluded_section_kinds: [], section_kind_levels: {}, locked_section_kinds: [],
                 daily_section_kinds: [], section_kind_variants: {} }
    described_class.new(**defaults.merge(values), stored: defaults.merge(stored))
  end

  let(:thirds) { ExerciseSection.thirds.map(&:key) }

  it "has no problems and no change for settings equal to the stored ones" do
    unchanged = settings(section_kind_weights: { "challenge" => 2.0 }, stored: { section_kind_weights: { "challenge" => 2.0 } })

    expect(unchanged.problems).to be_empty
    expect(unchanged.changed?).to be(false)
  end

  it "leaves an unchanged field alone, so a kind retired from the registry never refuses an unrelated save" do
    retired = { section_kind_levels: { "retired_kind" => "senior" }, locked_section_kinds: [ "retired_kind" ] }

    expect(settings(**retired, stored: retired).problems).to be_empty
    expect(settings(**retired, stored: {}).problems.map(&:first)).to include(:section_kind_levels, :locked_section_kinds)
  end

  it "refuses a field it doesn't know, so a misspelt column fails instead of going unchecked" do
    expect { described_class.new(section_kind_weight: {}) }.to raise_error(ArgumentError)
  end

  it "says which fields changed" do
    edited = settings(locked_section_kinds: [ "pattern" ], section_kind_levels: { "pattern" => "senior" })

    expect(edited.changed?).to be(true)
    expect(edited.changed?(:section_kind_weights)).to be(false)
    expect(edited.changed?(:section_kind_weights, :locked_section_kinds)).to be(true)
  end

  it "checks only the weights a save adds or changes, against the rotatable kinds and the multipliers" do
    stored = { section_kind_weights: { "retired_kind" => 4.0 } }

    expect(settings(section_kind_weights: { "retired_kind" => 4.0, "challenge" => 0.5 }, stored: stored).problems).to be_empty
    expect(settings(section_kind_weights: { "nope" => 3 }).problems).to contain_exactly(
      [ :section_kind_weights, "names an unknown section kind: nope" ],
      [ :section_kind_weights, a_string_starting_with("has an unsupported weight for nope") ]
    )
    expect(settings(section_kind_weights: [ 1 ]).problems).to eq([ [ :section_kind_weights, "must be an object" ] ])
  end

  it "refuses a weight on a kind the pair makes daily" do
    expect(settings(daily_section_kinds: %w[challenge code_review], section_kind_weights: { "challenge" => 2.0 }).problems)
      .to eq([ [ :section_kind_weights, "names an unknown section kind: challenge" ] ])
  end

  it "accepts a weight on a stored extra section the setting leaves rotating" do
    expect(settings(daily_section_kinds: %w[code_review design_comparison challenge],
                    section_kind_weights: { "challenge" => 2.0 }).problems).to eq([])
  end

  it "accepts a weight on a former fixed extra now offered by the recommendation pool" do
    expect(settings(daily_section_kinds: %w[code_review design_comparison challenge],
                    section_kind_weights: { "challenge" => 2.0 }).problems)
      .to eq([])
  end

  it "uses the same regular preference pair for every historical count" do
    [ nil, *User::DAILY_SECTION_COUNTS ].each do |count|
      user = User.new(daily_section_kinds: %w[code_review design_comparison challenge], daily_section_count: count)
      value = described_class.for(user)

      expect(value.daily).to eq(DailyKinds::DEFAULT)
    end
  end

  it "accepts an exclusion that skips every kind in an optional group, whether the exclusions or the pair moved" do
    expect(settings(excluded_section_kinds: thirds).problems).to eq([])
    expect(settings(excluded_section_kinds: %w[plan_review ambiguity_hunt pseudocode_to_code]).problems).to eq([])

    moved_pair = settings(excluded_section_kinds: %w[architecture security_review challenge], daily_section_kinds: %w[parsons_problem code_review],
                          stored: { excluded_section_kinds: %w[architecture security_review challenge] })
    expect(moved_pair.problems).to eq([])
  end

  it "accepts a weight and Skip for another fourth while the pair holds a fourth" do
    expect(settings(daily_section_kinds: %w[code_review plan_review], section_kind_weights: { "ambiguity_hunt" => 2.0 },
                    excluded_section_kinds: %w[pseudocode_to_code]).problems).to eq([])
  end

  it "refuses levels and locks outside the vocabularies, and a lock with no level" do
    expect(settings(section_kind_levels: { "pattern" => "nope" }).problems)
      .to eq([ [ :section_kind_levels, "has an unsupported level for pattern, which must be one of #{KindDifficulty::LEVELS.join(', ')}" ] ])
    expect(settings(locked_section_kinds: [ "pattern" ]).problems)
      .to eq([ [ :locked_section_kinds, "locks pattern without a difficulty target" ] ])
    expect(settings(locked_section_kinds: "pattern").problems).to eq([ [ :locked_section_kinds, "must be a list" ] ])
  end

  it "refuses a pair DailyKinds does not accept" do
    expect(settings(daily_section_kinds: %w[nope]).problems.map(&:first)).to eq([ :daily_section_kinds ])
  end

  it "merges the stored entries for controls the pair hides back into a save, and leaves other fields alone" do
    hidden = settings(daily_section_kinds: %w[challenge parsons_problem], section_kind_weights: { "challenge" => 2.0 },
                      excluded_section_kinds: %w[parsons_problem])

    expect(hidden.keep_unrendered(section_kind_weights: { "architecture" => 0.5 }, excluded_section_kinds: []))
      .to eq(section_kind_weights: { "challenge" => 2.0, "architecture" => 0.5 }, excluded_section_kinds: %w[parsons_problem])
    expect(hidden.keep_unrendered(name: "Kept")).to eq(name: "Kept")
  end

  it "keeps stored weights outside the posted roster and passes posted levels and locks through for every pair" do
    [ [], %w[code_review plan_review], %w[challenge parsons_problem] ].each do |pair|
      stored = settings(daily_section_kinds: pair, section_kind_weights: { "pattern" => 2.0 },
                        section_kind_levels: { "challenge" => "senior" }, locked_section_kinds: %w[challenge])

      expect(stored.keep_unrendered({ section_kind_weights: {}, section_kind_levels: {}, locked_section_kinds: [] }, %w[challenge]))
        .to eq({ section_kind_weights: { "pattern" => 2.0 }, section_kind_levels: {}, locked_section_kinds: [] }), pair.inspect
    end
  end

  it "allows the newly visible weight of a former fixed extra to be cleared" do
    pinned = settings(daily_section_kinds: %w[code_review design_comparison challenge],
                      section_kind_weights: { "challenge" => 2.0 })

    expect(pinned.keep_unrendered(section_kind_weights: {})).to eq(section_kind_weights: {})
  end

  it "accepts only a kind's standing types and checks only the entries a save adds or changes" do
    expect(settings(section_kind_variants: { "code_review" => "test_file" }).problems).to be_empty
    expect(settings(section_kind_variants: { "code_review" => "bug_hunt" }).problems.map(&:first)).to eq([ :section_kind_variants ])
    expect(settings(section_kind_variants: { "pattern" => "test_file" }).problems.map(&:first)).to eq([ :section_kind_variants ])
    expect(settings(section_kind_variants: [ "test_file" ]).problems.map(&:first)).to eq([ :section_kind_variants ])

    retired = { section_kind_variants: { "code_review" => "retired_type" } }
    expect(settings(**retired, stored: retired).problems).to be_empty
  end

  it "accepts a support mode only for a kind whose support choice can't share its variant slot, and checks only changed entries" do
    expect(settings(section_kind_support_modes: { "code_review" => "guided" }).problems).to be_empty
    expect(settings(section_kind_support_modes: { "code_review" => "independent" }).changed?(:section_kind_support_modes)).to be(true)
    [ { "code_review" => "code_review_guided" }, { "code_review" => nil }, { "pattern" => "guided" }, { "unknown_kind" => "guided" }, [ "guided" ] ]
      .each do |posted|
        expect(settings(section_kind_support_modes: posted).problems.map(&:first)).to eq([ :section_kind_support_modes ]), posted.inspect
      end

    retired = { section_kind_support_modes: { "retired_kind" => "guided" } }
    expect(settings(**retired, stored: retired).problems).to be_empty
  end

  it "refuses an empty type for a kind with no stored entry, since Automatic is the entry left out" do
    [ { "pattern" => nil }, { "unknown_kind" => nil }, { "code_review" => nil } ].each do |posted|
      expect(settings(section_kind_variants: posted).problems.map(&:first)).to eq([ :section_kind_variants ])
    end
  end

  it "merges stored types for kinds with no type control back into a save" do
    stored = settings(section_kind_variants: { "code_review" => "test_file", "retired_kind" => "x", "challenge" => "kept" })
    attrs = stored.keep_unrendered({ section_kind_variants: {} })

    expect(attrs[:section_kind_variants]).to eq("challenge" => "kept")
  end

  it "merges stored support modes for kinds with no support control back into a save" do
    stored = settings(section_kind_support_modes: { "code_review" => "guided", "retired_kind" => "guided", "challenge" => "kept" })
    attrs = stored.keep_unrendered({ section_kind_support_modes: {} })

    expect(attrs[:section_kind_support_modes]).to eq("challenge" => "kept")
  end

  it "reads a user whose process loaded its columns before the types column existed" do
    user = User.new
    allow(user).to receive(:has_attribute?).and_call_original
    allow(user).to receive(:has_attribute?).with(:section_kind_variants).and_return(false)
    expect(user).not_to receive(:section_kind_variants)

    expect(described_class.for(user).changed?).to be(false)
  end
end
