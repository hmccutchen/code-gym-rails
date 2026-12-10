require "rails_helper"

RSpec.describe RecallObjectivePick do
  let(:today) { Date.new(2026, 12, 10) }

  def objective(concept, purpose: "retention", bucket: "ruby_rails", finding_key: nil)
    RecallObjectives::Objective.new(concept: concept, bucket: bucket, purpose: purpose,
      criterion: (purpose == "reinforcement" ? "per_parent_association_query" : nil),
      criterion_version: (purpose == "reinforcement" ? 1 : nil), finding_key: finding_key)
  end

  def seen(*objectives) = objectives.to_h { |entry| [ [ entry.concept, entry.bucket ], today - 20 ] }

  def pick(objectives, encounters: seen(*objectives), exercise_concepts: [], finding_key: nil, history: [])
    described_class.pick(objectives: objectives, encounters: encounters, exercise_concepts: exercise_concepts,
      finding_key: finding_key, history: history)
  end

  it "picks nothing without an objective the learner has answered before" do
    n_plus_one = objective("n_plus_one")
    expect(pick([])).to be_nil
    expect(pick([ n_plus_one ], encounters: {})).to be_nil
    expect(pick([ n_plus_one ], encounters: { [ "n_plus_one", "javascript" ] => today - 3 })).to be_nil
  end

  it "drops an objective whose concept a section of today's exercise carries" do
    n_plus_one = objective("n_plus_one")
    callbacks = objective("callbacks")
    expect(pick([ n_plus_one, callbacks ], exercise_concepts: [ "n_plus_one" ])).to eq(callbacks)
    expect(pick([ n_plus_one ], exercise_concepts: [ "n_plus_one" ])).to be_nil
  end

  it "drops the reinforcement today's exercise already targets, keeping other findings" do
    targeted = objective("n_plus_one", purpose: "reinforcement", finding_key: "target")
    other = objective("transaction_safety", purpose: "reinforcement", finding_key: "other")
    expect(pick([ targeted, other ], finding_key: "target")).to eq(other)
    expect(pick([ targeted ], finding_key: "target")).to be_nil
  end

  it "prefers the least recently recalled concept, then reinforcement, then a stable order" do
    retention = objective("callbacks")
    reinforcement = objective("n_plus_one", purpose: "reinforcement", finding_key: "key")
    later = objective("transaction_safety")
    both = [ later, retention, reinforcement ]
    expect(pick(both)).to eq(reinforcement)

    recalled = [ { concept: "n_plus_one", bucket: "ruby_rails", date: today - 1 } ]
    expect(pick(both, history: recalled)).to eq(retention)

    older = [ { concept: "callbacks", bucket: "ruby_rails", date: today - 5 }, { concept: "n_plus_one", bucket: "ruby_rails", date: today - 1 },
              { concept: "transaction_safety", bucket: "ruby_rails", date: today - 2 } ]
    expect(pick(both, history: older)).to eq(retention)
    expect(pick(both.reverse, history: recalled)).to eq(pick(both, history: recalled))
  end
end
