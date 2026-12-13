require "rails_helper"

RSpec.describe SectionAids do
  let(:sections) { %w[pattern code_review] }

  describe ".read" do
    it "reads an empty value as unrecorded with no aid" do
      aids = described_class.read({})

      expect(aids.section("pattern")).to have_attributes(recorded: false, hint?: false, reference?: false, duck?: false)
      expect(aids.to_h).to eq({})
    end

    it "reads a malformed value as unrecorded without raising" do
      [ nil, [], "hint", 3, { "sections" => [] }, { "sections" => "x", "recorded" => "yes" } ].each do |raw|
        aids = described_class.read(raw)

        expect(aids.section("pattern").recorded).to be(false)
        expect(aids.to_h).to eq({})
      end
    end

    it "reads a recorded flag without a sections hash as unrecorded" do
      [ { "recorded" => true }, { "sections" => [], "recorded" => true } ].each do |raw|
        expect(described_class.read(raw).section("pattern").recorded).to be(false)
      end
    end

    it "keeps a recorded snapshot with no help as recorded" do
      expect(described_class.read("sections" => {}, "recorded" => true).section("pattern").recorded).to be(true)
    end

    it "drops malformed entries inside an otherwise valid record" do
      raw = { "sections" => { "pattern" => { "hint" => "yes", "reference" => true, "duck_turns" => -1, "duck_cleared" => 2, "other" => true },
                              "code_review" => "hint" }, "recorded" => true }

      expect(described_class.read(raw).to_h)
        .to eq("sections" => { "pattern" => { "reference" => true, "duck_cleared" => 2 } }, "recorded" => true)
    end

    it "reads a recorded row's aids per section" do
      aids = described_class.read("sections" => { "pattern" => { "hint" => true, "duck_turns" => 2 } }, "recorded" => true)

      expect(aids.section("pattern")).to have_attributes(recorded: true, hint?: true, reference?: false, duck?: true)
      expect(aids.section("code_review")).to have_attributes(recorded: true, hint?: false, reference?: false, duck?: false)
    end
  end

  describe "#merge_draft" do
    it "adds the hint and the reference for an active section" do
      merged = described_class.read({}).merge_draft({ "pattern" => %w[hint reference] }, sections: sections)

      expect(merged.to_h).to eq("sections" => { "pattern" => { "hint" => true, "reference" => true } })
      expect(merged.section("pattern").recorded).to be(false)
    end

    it "never removes an aid when a later save leaves it out" do
      first = described_class.read({}).merge_draft({ "pattern" => %w[hint] }, sections: sections)
      later = described_class.read(first.to_h).merge_draft({ "pattern" => %w[reference] }, sections: sections)
      empty = described_class.read(later.to_h).merge_draft({ "pattern" => [] }, sections: sections)
      missing = described_class.read(empty.to_h).merge_draft(nil, sections: sections)

      expect(missing.to_h).to eq("sections" => { "pattern" => { "hint" => true, "reference" => true } })
    end

    it "ignores inactive sections, unknown tokens and any Duck value the page sends" do
      incoming = { "challenge" => %w[hint], "pattern" => [ "duck", "duck_turns", "explain", 1, nil ],
                   "code_review" => "hint", "duck_turns" => %w[hint] }

      expect(described_class.read({}).merge_draft(incoming, sections: sections).to_h).to eq({})
    end

    it "keeps a recorded row's Duck counts and flag when called on one" do
      recorded = described_class.read("sections" => { "pattern" => { "duck_turns" => 1 } }, "recorded" => true)

      expect(recorded.merge_draft({ "pattern" => %w[hint] }, sections: sections).to_h)
        .to eq("sections" => { "pattern" => { "duck_turns" => 1, "hint" => true } }, "recorded" => true)
    end
  end

  describe "#record" do
    it "adds the Duck counts to the draft's aids and marks the record" do
      draft = described_class.read({}).merge_draft({ "pattern" => %w[hint] }, sections: sections)
      recorded = draft.record(duck_use: { "pattern" => { turns: 2, cleared: 1 },
                                          "code_review" => { turns: 1, cleared: 0 } })

      expect(recorded.to_h).to eq(
        "sections" => { "pattern" => { "hint" => true, "duck_turns" => 2, "duck_cleared" => 1 },
                        "code_review" => { "duck_turns" => 1, "duck_cleared" => 0 } },
        "recorded" => true
      )
    end

    it "stores the plain turn and clear numbers under the stored key names" do
      recorded = described_class.read({}).record(duck_use: { "pattern" => { turns: 2, cleared: 1 } })

      expect(recorded.to_h).to eq("sections" => { "pattern" => { "duck_turns" => 2, "duck_cleared" => 1 } }, "recorded" => true)
    end

    it "leaves out a section whose turns and clears are both zero" do
      recorded = described_class.read({}).record(duck_use: { "pattern" => { turns: 0, cleared: 0 },
                                                             "code_review" => { turns: 0, cleared: 1 } })

      expect(recorded.to_h).to eq("sections" => { "code_review" => { "duck_turns" => 0, "duck_cleared" => 1 } }, "recorded" => true)
    end

    it "keeps a draft's hint for a section the Duck was never asked about" do
      draft = described_class.read({}).merge_draft({ "pattern" => %w[hint] }, sections: sections)

      expect(draft.record(duck_use: { "pattern" => { turns: 0, cleared: 0 } }).to_h)
        .to eq("sections" => { "pattern" => { "hint" => true } }, "recorded" => true)
    end

    it "marks a record that holds no aid, so it reads differently from an old row" do
      recorded = described_class.read({}).record(duck_use: {})

      expect(recorded.to_h).to eq("sections" => {}, "recorded" => true)
      expect(described_class.read(recorded.to_h).section("pattern"))
        .to have_attributes(recorded: true, hint?: false, reference?: false, duck?: false)
    end
  end
end
