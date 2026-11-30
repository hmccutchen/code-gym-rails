require "rails_helper"

RSpec.describe DailyResponse, "visible draft confirmation", type: :model do
  let(:exercise) do
    DailyExercise.new(id: 123, language: "ruby_rails", section_order: %w[architecture parsons_problem],
      problem_set: { "architecture" => { "question" => "q", "answer_scaffold" => [ "Choice:", "Reason:" ] },
        "parsons_problem" => { "blocks" => %w[alpha beta] } })
  end
  let(:saved) { described_class.new(daily_exercise: exercise, answers: { "parsons_problem" => "order:0,1" }, section_ratings: {}) }
  let(:visible) do
    { "architecture" => ExerciseSection::Architecture.scaffold_template(exercise.problem_set.fetch("architecture")),
      "parsons_problem" => ExerciseSection::ParsonsProblem.token_answer(answer: "order:0,1", exercise: exercise,
        key: "parsons_problem", section_data: exercise.problem_set.fetch("parsons_problem")) }
  end

  it "compares scaffold-only text and tokenized Parsons input through existing normalization" do
    expect(saved.matches_visible_draft?(visible, {})).to be(true)
    expect(saved.answers).to eq("parsons_problem" => "order:0,1")
  end

  it "rejects a stale or forged Parsons order rather than dropping it from the comparison" do
    expect(saved.matches_visible_draft?(visible.merge("parsons_problem" => "order:0,1"), {})).to be(false)
  end

  it "requires omitted and non-null skipped ratings to agree" do
    saved.section_ratings = { "architecture" => "too_hard" }
    expect(saved.matches_visible_draft?(visible, {})).to be(false)
    expect(saved.matches_visible_draft?(visible, { "architecture" => "too_hard" })).to be(true)
    expect(saved.matches_visible_draft?(visible, { "architecture" => nil })).to be(false)
  end

  [ nil, [], "bad" ].each do |malformed|
    it "rejects #{malformed.inspect} instead of treating it as a blank map" do
      expect(saved.matches_visible_draft?(malformed, {})).to be(false)
      expect(saved.matches_visible_draft?(visible, malformed)).to be(false)
    end
  end

  it "rejects non-string answers and unknown fields" do
    expect(saved.matches_visible_draft?(visible.merge("architecture" => nil), {})).to be(false)
    expect(saved.matches_visible_draft?(visible.merge("unknown" => ""), {})).to be(false)
    expect(saved.matches_visible_draft?(visible, { "unknown" => nil })).to be(false)
  end
end
