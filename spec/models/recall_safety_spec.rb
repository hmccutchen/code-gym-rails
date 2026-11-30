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
end
