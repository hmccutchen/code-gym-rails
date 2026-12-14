require "rails_helper"

RSpec.describe RecallSafety do
  let(:question) { RecallQuestionBank.all.first }
  let(:section) { { "concept" => "build_vs_buy", "question" => "Which option meets the team's constraints?", "scenario" => "A team can build an internal tool or purchase one.", "options" => [ "Build", "Buy" ] } }
  let(:exercise) { DailyExercise.new(language: "ruby_rails", section_order: %w[architecture], problem_set: { "architecture" => section }) }

  it "requires a positive compatible context" do
    expect(described_class.safe?(question, exercise)).to be(true)
    exercise.problem_set["architecture"]["concept"] = "data_ownership"
    expect(described_class.safe?(question, exercise)).to be(false)
  end

  it "rejects direct and related reasoning even inside nested current content" do
    [ { "concept" => "array_mutation_pitfalls" }, { "options" => [ "Use array mutation to reduce memory" ] },
      { "reference" => { "explanation" => "Aliasing may change shared data." } } ].each do |collision|
      exercise.problem_set["architecture"] = section.merge(collision)
      expect(described_class.safe?(question, exercise)).to be(false)
    end
  end

  it "omits recall beside every kind without an explicit safe-context facet" do
    (ExerciseSection.keys - [ "architecture" ]).each do |key|
      exercise.section_order = [ key ]
      exercise.problem_set = { key => section }
      expect(described_class.safe?(question, exercise)).to be(false), key
    end
  end

  it "checks every current section without changing the set" do
    exercise.section_order << "code_review"
    exercise.problem_set["code_review"] = { "concept" => "memoization", "issue" => "A hidden issue" }
    original = exercise.attributes.deep_dup
    expect(described_class.safe?(question, exercise)).to be(false)
    expect(exercise.attributes).to eq(original)
  end

  it "uses historical layout fallback without admitting a hidden kind" do
    exercise.section_order = nil
    exercise.problem_set = { "code_review" => section, "design_comparison" => section }
    expect(described_class.safe?(question, exercise)).to be(false)
  end

  it "fails closed on malformed or absent content" do
    [ {}, { "architecture" => nil }, { "architecture" => {} }, { "architecture" => { "concept" => "build_vs_buy" } } ].each do |set|
      exercise.problem_set = set
      expect(described_class.safe?(question, exercise)).to be(false)
    end
  end

  def ingested(field)
    provider_set = { "architecture" => section.merge(field => [ "Choose the hosted option." ]) }
    ProblemSetIngest.call(provider_set, language: "ruby_rails", expected_keys: %w[architecture], daily: DailyKinds::DEFAULT).problem_set
  end

  it "rejects an architecture section carrying unexpected planted_ambiguities after ingest" do
    exercise.problem_set = ingested("planted_ambiguities")

    expect(exercise.problem_set.fetch("architecture")).to have_key("planted_ambiguities")
    expect(described_class.safe?(question, exercise)).to be(false)
  end

  it "never sees a provider-sent answer_key on an architecture section, since ingest drops it" do
    expect(ingested("answer_key").fetch("architecture")).not_to have_key("answer_key")
  end

  ExerciseSection.all_answer_key_fields.product([ nil, [], {}, "Hidden reasoning" ]).each do |field, value|
    it "rejects the presence of #{field} even with #{value.inspect}" do
      exercise.problem_set["architecture"][field] = value
      expect(described_class.safe?(question, exercise)).to be(false)
    end
  end
end
