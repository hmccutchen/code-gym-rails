require "rails_helper"

RSpec.describe RecallQuestionBank do
  let(:entry) do
    { "id" => "array-alias", "version" => 1, "concept" => "array_mutation_pitfalls", "bucket" => "ruby_rails",
      "stem" => "Two variables refer to one array. One sorts it in place. What does the other see?",
      "choices" => [ { "id" => "a", "text" => "The sorted array" }, { "id" => "b", "text" => "A separate original copy" },
        { "id" => "c", "text" => "An empty array" } ], "correct_choice_id" => "a", "explanation" => "Both refer to the same object.",
      "sources" => [ "app/models/glossary.rb#array mutation" ],
      "safe_contexts" => [ { "kind" => "architecture", "concept" => "build_vs_buy" } ],
      "conflict_concepts" => %w[array_mutation_pitfalls], "conflict_terms" => %w[array mutation alias sort] }
  end

  it "loads versioned content with a bounded public projection" do
    question = described_class.new([ entry ]).all.sole
    expect(question.public_payload.keys).to contain_exactly(:id, :version, :stem, :choices)
    expect(question.choice?("a")).to be(true)
    expect(question.correct?("b")).to be(false)
    expect(question.choices).to be_frozen
    expect(question.choices.first).to be_frozen
  end

  it "keeps historical versions addressable" do
    bank = described_class.new([ entry, entry.merge("version" => 2, "stem" => "A revised stem?") ])
    expect(bank.find("array-alias", 1).stem).to eq(entry.fetch("stem"))
    expect(bank.find("unknown", 1)).to be_nil
    expect(bank.all.map(&:version)).to eq([ 2 ])
  end

  {
    "unknown concept" => { "concept" => "invented" },
    "unknown bucket" => { "bucket" => "python" },
    "ambiguous key" => { "correct_choice_id" => "z" },
    "missing source" => { "sources" => [] },
    "unreviewable context" => { "safe_contexts" => [] },
    "empty explanation" => { "explanation" => " " },
    "extra property" => { "unexpected" => true },
    "bad version" => { "version" => "1" },
    "unknown safety context" => { "safe_contexts" => [ { "kind" => "architecture", "concept" => "invented" } ] }
  }.each do |label, change|
    it "rejects #{label}" do
      expect { described_class.new([ entry.merge(change) ]) }.to raise_error(ArgumentError)
    end
  end

  it "rejects duplicate IDs, texts, and question versions" do
    [ entry.fetch("choices").first(2), entry.fetch("choices") + [ entry.fetch("choices").first ],
      entry.fetch("choices").map { |choice| choice.merge("text" => "Same") } ].each do |choices|
      expect { described_class.new([ entry.merge("choices" => choices) ]) }.to raise_error(ArgumentError)
    end
    expect { described_class.new([ entry, entry ]) }.to raise_error(ArgumentError)
  end

  it "loads a broad bank and fingerprints every version" do
    questions = described_class.all
    expect(questions.size).to be_between(20, 30).inclusive
    expect(questions.map(&:bucket).uniq).to contain_exactly("ruby_rails", "javascript", "architecture")
    fingerprints = YAML.safe_load_file(Rails.root.join("spec/fixtures/recall_question_versions.yml"))
    entries = YAML.safe_load_file(Rails.root.join("config/recall_questions.yml"))
    expect(fingerprints.keys).to match_array(entries.map { |entry| "#{entry.fetch('id')}:#{entry.fetch('version')}" })
    fingerprints.each do |identity, fingerprint|
      id, version = identity.split(":")
      question = described_class.find(id, Integer(version))
      expect(question).to be_present
      expect(Digest::SHA256.hexdigest(question.to_h.to_json)).to eq(fingerprint)
    end
    described_class.all.each do |question|
      expect(described_class.find(question.id, question.version)).to eq(question)
      expect(question.public_payload).not_to have_key(:correct_choice_id)
      expect(question.public_payload).not_to have_key(:explanation)
    end
  end
end
