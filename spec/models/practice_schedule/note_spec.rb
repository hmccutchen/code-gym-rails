require "rails_helper"

RSpec.describe PracticeSchedule::Note do
  let(:note) do
    { "version" => 2, "policy" => 2, "sequence" => 4, "initial_ready" => true,
      "regular_kinds" => %w[code_review design_comparison], "selected_kinds" => %w[pattern],
      "assignments" => {}, "continuation" => { "kind_service" => { "pattern" => 4 }, "service" => {} } }
  end

  it "identifies only integer single-slot format versions" do
    [ 2, 3 ].each do |version|
      expect(described_class.single?(note.merge("version" => version))).to be(true)
    end
    [ 1, 2.0, 3.0, nil, 4, "2", "3" ].each do |version|
      expect(described_class.single?(note.merge("version" => version))).to be(false)
    end
    [ nil, {}, [], 2 ].each do |value|
      expect(described_class.single?(value)).to be(false)
    end
  end

  it "reads the single-slot continuation without legacy turn fields" do
    expect(described_class.decode(note)).to eq(note)
    expect(described_class.decode(note)).not_to equal(note)
  end

  it "retains registered kinds outside current preferences in committed service" do
    note["continuation"]["kind_service"]["architecture"] = 1
    expect(described_class.decode(note)).to eq(note)
  end

  it "rejects unknown fields, kinds and impossible service sequences" do
    changes = [ { "phase" => nil }, { "version" => 2.0 }, { "selected_kinds" => [] },
      { "continuation" => { "kind_service" => { "unknown" => 1 }, "service" => {} } },
      { "continuation" => { "kind_service" => { "pattern" => 5 }, "service" => {} } },
      { "continuation" => { "kind_service" => { "pattern" => -1 }, "service" => {} } },
      { "continuation" => { "kind_service" => { "pattern" => 1.0 }, "service" => {} } } ]
    changes.each do |change|
      expect { described_class.decode(note.merge(change)) }.to raise_error(ArgumentError)
    end
  end

  it "reads a pair of two fourth kinds and a set holding two of them" do
    two_fourths = note.merge("regular_kinds" => %w[plan_review ambiguity_hunt], "selected_kinds" => %w[plan_review pseudocode_to_code])

    expect(described_class.decode(two_fourths)).to eq(two_fourths)
    expect(described_class.decode(two_fourths.merge("version" => 3, "continuation" => {
      "kind_service" => { "ruby_rails" => { "pattern" => 4 } }, "service" => {} }))).to include("regular_kinds" => %w[plan_review ambiguity_hunt])
  end

  it "still rejects repeated, unknown, empty or oversized kind lists" do
    [ %w[plan_review plan_review], %w[plan_review retired_kind], [], %w[code_review pattern plan_review ambiguity_hunt pseudocode_to_code] ].each do |kinds|
      expect { described_class.decode(note.merge("regular_kinds" => kinds)) }.to raise_error(ArgumentError), kinds.inspect
      expect { described_class.decode(note.merge("selected_kinds" => kinds)) }.to raise_error(ArgumentError), kinds.inspect
    end
  end

  it "preserves strict assignment and service identity validation" do
    note["assignments"] = { "pattern" => { "concept" => "sync_vs_async", "bucket" => "architecture",
      "reason" => "retention", "adjustment" => "normal" } }
    expect { described_class.decode(note) }.to raise_error(ArgumentError)
  end
end

RSpec.describe PracticeSchedule::Note, "language-aware continuation" do
  let(:note) do
    { "version" => 3, "policy" => 2, "sequence" => 4, "initial_ready" => true,
      "regular_kinds" => %w[code_review design_comparison], "selected_kinds" => %w[pattern],
      "assignments" => {}, "continuation" => { "kind_service" => {
        "ruby_rails" => { "pattern" => 4 }, "javascript" => { "code_review" => 2 }
      }, "service" => { "ruby_rails" => { "pattern" => {
        "last_lane" => "practice", "last_maintenance" => nil,
        "concepts" => [ { "concept" => "memoization", "bucket" => "ruby_rails", "sequence" => 4 } ]
      } } } } }
  end

  it "reads independent generated-language service and returns an isolated copy" do
    decoded = described_class.decode(note)
    expect(decoded).to eq(note)
    decoded["continuation"]["kind_service"]["ruby_rails"]["pattern"] = 1
    expect(note.dig("continuation", "kind_service", "ruby_rails", "pattern")).to eq(4)
  end

  it "rejects assignment service without a generated-language namespace" do
    malformed = note.deep_dup
    malformed["continuation"]["service"] = note.dig("continuation", "service", "ruby_rails")
    expect { described_class.decode(malformed) }.to raise_error(ArgumentError)
  end

  it "rejects a non-integer version without accepting a single-slot schema" do
    expect { described_class.decode(note.merge("version" => 3.0)) }.to raise_error(ArgumentError)
  end

  it "rejects unknown languages, legacy flat maps and impossible sequences" do
    [ { "mixed" => {} }, { "other" => {} }, { "pattern" => 4 },
      { "ruby_rails" => { "unknown" => 1 } }, { "javascript" => { "pattern" => 5 } },
      { "ruby_rails" => { "pattern" => -1 } }, { "ruby_rails" => { "pattern" => 1.0 } },
      { "ruby_rails" => [] } ].each do |service|
      malformed = note.deep_dup
      malformed["continuation"]["kind_service"] = service
      expect { described_class.decode(malformed) }.to raise_error(ArgumentError)
    end
  end
end

RSpec.describe PracticeSchedule::Note, "historical format one" do
  include LegacyPracticeNotes

  let(:daily) { DailyKinds::DEFAULT }

  def note(pair: daily) = format_one_note(regular: pair.map(&:key))

  it "reads a recorded variety turn with its omission and cursor" do
    recorded = format_one_note(selected: %w[code_review pattern], sequence: 4, initial_ready: true, phase: 0,
      omitted: "design_comparison")

    expect(described_class.decode(recorded)).to eq(recorded)
    expect(recorded["continuation"]).to include("next_phase" => 1, "next_kind_index" => 1, "last_omitted_kind" => "design_comparison")
  end

  it "reads a recorded turn that held two fourth kinds" do
    recorded = format_one_note(selected: %w[plan_review ambiguity_hunt])

    expect(described_class.decode(recorded)).to eq(recorded)
  end

  it "rejects malformed or unknown notes instead of inventing a fresh cycle" do
    [ nil, [], { "version" => 99 }, note.deep_merge("continuation" => { "next_kind_index" => -1 }),
      note.merge("phase" => PracticeSchedule::Turns::CYCLE), note.merge("omitted_kind" => "pattern") ].each do |bad|
      expect { described_class.decode(bad) }.to raise_error(ArgumentError)
    end
    expect(described_class.decode({})).to eq({})
  end

  it "raises on invalid identities and incompatible kind buckets rather than omitting assignments" do
    recorded = note
    assigned = recorded.fetch("selected_kinds").first
    valid = { "concept" => "memoization", "bucket" => "ruby_rails", "reason" => "support", "adjustment" => "support" }
    recorded["assignments"] = { assigned => valid }
    expect(described_class.decode(recorded)).to eq(recorded)
    [ { "concept" => nil }, { "concept" => :memoization }, { "concept" => "invented" },
      { "bucket" => [] }, { "bucket" => "invented" } ].each do |change|
      bad = recorded.deep_dup
      bad["assignments"][assigned].merge!(change)
      expect { described_class.decode(bad) }.to raise_error(ArgumentError)
    end
    wrong_kind = note(pair: [ ExerciseSection::Architecture, ExerciseSection::Pattern ])
    wrong_kind["assignments"] = { "architecture" => valid }
    expect { described_class.decode(wrong_kind) }.to raise_error(ArgumentError)
  end

  it "refuses an ordinary kind assignment to a globally valid special-bucket identity" do
    recorded = note
    recorded["assignments"] = { "code_review" => {
      "concept" => "sync_vs_async", "bucket" => "architecture", "reason" => "support", "adjustment" => "support"
    } }

    expect { described_class.decode(recorded) }.to raise_error(ArgumentError, "Invalid practice schedule format")
  end

  [ [ "code_review", "architecture", "sync_vs_async" ], [ "architecture", "ruby_rails", "memoization" ] ].each do |kind, bucket, concept|
    it "refuses service-only #{kind}/#{bucket} identities even when the global pair is valid" do
      recorded = note
      recorded["continuation"]["service"] = { kind => {
        "last_lane" => "practice", "last_maintenance" => nil,
        "concepts" => [ { "concept" => concept, "bucket" => bucket, "sequence" => recorded.fetch("sequence") } ]
      } }

      expect(recorded["assignments"]).to eq({})
      expect { described_class.decode(recorded) }.to raise_error(ArgumentError, "Invalid practice schedule format")
    end
  end

  it "accepts Ruby, JavaScript and special-kind assignments with matching service identities" do
    [ [ "code_review", "ruby_rails", "memoization" ], [ "code_review", "javascript", "closures" ],
      [ "architecture", "architecture", "sync_vs_async" ] ].each do |kind, bucket, concept|
      recorded = note(pair: [ ExerciseSection.for(kind), ExerciseSection::Pattern ])
      recorded["assignments"] = { kind => { "concept" => concept, "bucket" => bucket, "reason" => "support", "adjustment" => "support" } }
      recorded["continuation"]["service"] = { kind => {
        "last_lane" => "practice", "last_maintenance" => nil,
        "concepts" => [ { "concept" => concept, "bucket" => bucket, "sequence" => recorded.fetch("sequence") } ]
      } }

      expect(described_class.decode(recorded)).to eq(recorded)
    end
  end

  it "retains valid service for a registered kind absent from the current selected set" do
    recorded = note
    recorded["continuation"]["service"] = { "architecture" => {
      "last_lane" => "practice", "last_maintenance" => nil,
      "concepts" => [ { "concept" => "sync_vs_async", "bucket" => "architecture", "sequence" => recorded.fetch("sequence") } ]
    } }

    expect(recorded["selected_kinds"]).not_to include("architecture")
    expect(described_class.decode(recorded)).to eq(recorded)
  end
end
