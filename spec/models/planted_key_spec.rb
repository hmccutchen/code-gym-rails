require "rails_helper"

RSpec.describe PlantedKey do
  describe ".text" do
    it "strips a string and keeps it whole, and gives nil for a blank or a non-string" do
      aggregate_failures do
        expect(described_class.text("  `find_each` loads in batches  ")).to eq("`find_each` loads in batches")
        expect(described_class.text("x" * (described_class::MAX_LENGTH + 50)).length).to eq(described_class::MAX_LENGTH + 50)
        expect(described_class.text("   ")).to be_nil
        expect(described_class.text(nil)).to be_nil
        expect(described_class.text(42)).to be_nil
        expect(described_class.text([ "issue" ])).to be_nil
      end
    end
  end

  describe ".read" do
    it "gives the planted key without the Guided step keys stored beside it, and the stored value as it is otherwise" do
      planted = { "issue" => "A loop queries each row.", "fix" => "Preload." }
      steps = { "part_2" => { "best" => "a", "why" => "W." } }

      aggregate_failures do
        expect(described_class.read("answer_key" => planted.merge("parts" => steps))).to eq(planted)
        expect(described_class.read("answer_key" => planted)).to equal(planted)
        expect(described_class.read("answer_key" => { "parts" => steps })).to be_nil
        expect(described_class.read("answer_key" => "raw")).to eq("raw")
        expect(described_class.read({})).to be_nil
        expect(described_class.read(nil)).to be_nil
      end
    end
  end

  describe ".read!" do
    it "gives the planted key, and fails loudly when a section has none" do
      planted = { "case" => "flawed", "evidence" => [] }

      expect(described_class.read!("answer_key" => planted.merge("parts" => {}))).to eq(planted)
      expect { described_class.read!({}) }.to raise_error(KeyError, /answer_key/)
      expect { ExerciseSection::CodeReview::PrReview::Grading.parse({ "ungradable" => true }, section: {}) }.to raise_error(KeyError)
    end
  end

  describe ".too_long?" do
    it "is true when any text in a cleaned key, however nested, runs past the limit" do
      long = "x" * (described_class::MAX_LENGTH + 1)

      aggregate_failures do
        expect(described_class.too_long?({ "issue" => "x" * described_class::MAX_LENGTH })).to be(false)
        expect(described_class.too_long?({ "issue" => "a", "fix" => long })).to be(true)
        expect(described_class.too_long?({ "flaws" => [ { "flaw" => "a", "pushback" => long } ] })).to be(true)
        expect(described_class.too_long?({ "missable_requirements" => [ "a", long ] })).to be(true)
        expect(described_class.too_long?(nil)).to be(false)
      end
    end
  end

  describe ".list" do
    it "maps each entry through the block, drops what comes back nil and keeps at most max" do
      list = described_class.list([ " a ", "", 3, "b", "c" ], max: 2) { |entry| described_class.text(entry) }

      expect(list).to eq(%w[a b])
    end

    it "gives an empty list for anything that isn't a list" do
      expect(described_class.list("a", max: 3) { |entry| entry }).to eq([])
      expect(described_class.list(nil, max: 3) { |entry| entry }).to eq([])
    end
  end

  describe ".fields" do
    it "keeps the named fields, cleaned, and gives nil unless every one survives" do
      key = { "issue" => " `user.posts` per row ", "fix" => "Preload them.", "extra" => "dropped" }

      expect(described_class.fields(key, %w[issue fix])).to eq("issue" => "`user.posts` per row", "fix" => "Preload them.")
      expect(described_class.fields(key.merge("fix" => " "), %w[issue fix])).to be_nil
      expect(described_class.fields("not a hash", %w[issue fix])).to be_nil
    end
  end

  describe ".quote_tally, the code-only part" do
    def unquoted(texts, within:, language:) = described_class.quote_tally(texts, within: within, scenario: nil, language: language).unresolved

    let(:code) { "def update\n  current_user.update(params[:user])\nend" }

    it "returns each backticked quote not found in the text, with whitespace collapsed on both sides" do
      aggregate_failures do
        expect(unquoted([ "`current_user.update(params[:user])` assigns everything" ], within: [ code ], language: "ruby_rails")).to eq([])
        expect(unquoted([ "`current_user.update(   params[:user])`" ], within: [ "current_user.update(\n params[:user])" ], language: "ruby_rails")).to eq([])
        expect(unquoted([ "`update!(params)` and `current_user`" ], within: [ code ], language: "ruby_rails")).to eq([ "update!(params)" ])
      end
    end

    it "ignores whitespace entirely, since formatting adds spaces the provider never wrote" do
      expect(unquoted([ "`{a: 1}` and `x+1`" ], within: [ "{ a: 1 }\ny = x + 1" ], language: "ruby_rails")).to eq([])
    end

    it "leaves a quote under three non-space characters unchecked, so a stray `.` neither passes nor fails" do
      expect(unquoted([ "`.` then `ab`" ], within: [ "nothing here" ], language: "ruby_rails")).to eq([])
      expect(unquoted([ "`.` then `abc`" ], within: [ "nothing here" ], language: "ruby_rails")).to eq([ "abc" ])
    end

    it "counts a text with no backticked quote as one unquoted part" do
      expect(unquoted([ "The update assigns everything.", "`current_user`" ], within: [ code ], language: "ruby_rails").size).to eq(1)
    end

    it "reads every text it is given, and ignores a missing one" do
      expect(unquoted([ "`nope`", nil ], within: [ code, nil ], language: "ruby_rails")).to eq([ "nope" ])
    end

    it "matches a quote that differs from the code only by a trailing comma" do
      expect(unquoted([ "`timeout: 5,`" ], within: [ "call(timeout: 5)" ], language: "ruby_rails")).to eq([])
    end

    it "applies the JavaScript rules when the language is JavaScript" do
      quote = [ "`return ids.map(id=>fetch(id))`" ]
      code = [ "return ids.map((id) => fetch(id));" ]

      expect(unquoted(quote, within: code, language: "javascript")).to eq([])
      expect(unquoted(quote, within: code, language: "ruby_rails")).to eq([ "return ids.map(id=>fetch(id))" ])
    end
  end

  describe ".store!" do
    it "writes a cleaned key back to the section, or deletes the key and keeps the section" do
      section = { "snippet" => "code", described_class::FIELD => { "issue" => " raw " } }

      described_class.store!(section, { "issue" => "raw" })
      expect(section).to eq("snippet" => "code", described_class::FIELD => { "issue" => "raw" })

      described_class.store!(section, nil)
      expect(section).to eq("snippet" => "code")
    end
  end
end
