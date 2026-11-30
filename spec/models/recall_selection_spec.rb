require "rails_helper"

RSpec.describe RecallSelection do
  let(:questions) { RecallQuestionBank.all }
  let(:today) { Date.new(2026, 11, 30) }
  let(:encounters) { questions.to_h { |question| [ [ question.concept, question.bucket ], today - 40 ] } }

  def pick(history: [], seen: encounters, candidates: questions)
    described_class.pick(questions: candidates, encounters: seen, history: history)
  end

  it "never picks unseen material" do
    expect(pick(seen: {})).to be_nil
    question = questions.first
    expect(pick(seen: { [ question.concept, question.bucket ] => today - 3 })).to eq(question)
  end

  it "rotates away from recently offered questions before considering difficulty" do
    first = pick
    history = [ { question_id: first.id, question_version: first.version, date: today - 1, status: "uncertain", result: nil } ]
    expect(pick(history: history)).not_to eq(first)
  end

  it "uses repeated difficulty only after least-recently-offered ranking" do
    a, b = questions.first(2)
    records = [ a, b ].flat_map do |question|
      [ 4, 2 ].map { |days| { question_id: question.id, question_version: question.version, date: today - days,
        concept: question.concept, bucket: question.bucket, status: "answered", result: question == b ? "incorrect" : "correct" } }
    end
    expect(pick(candidates: [ a, b ], history: records)).to eq(b)
    expect(pick(candidates: [ a, b ], history: records.map { |row| row.merge(status: "skipped", result: nil) })).to eq(a)
  end

  it "counts difficulty on distinct dates and ignores absent or invalidated activity" do
    a, b = questions.first(2)
    records = [ a, b ].map { |question| { question_id: question.id, date: today - 1, status: "skipped", result: nil } }
    records += Array.new(3) { { question_id: b.id, concept: b.concept, bucket: b.bucket, date: today - 1, status: "uncertain" } }
    expect(pick(candidates: [ a, b ], history: records)).to eq(a)
  end

  it "uses other questions for the same concept even when they are absent from today's safe candidates" do
    a, b = questions.first(2)
    history = [ 3, 2 ].map do |days|
      { question_id: "older-memo-question", concept: b.concept, bucket: b.bucket,
        date: today - days, status: "uncertain", result: nil }
    end
    expect(pick(candidates: [ a, b ], history: history)).to eq(b)
  end

  it "uses earliest encounter then stable ID as deterministic ties" do
    a, b = questions.first(2)
    expect(pick(candidates: [ b, a ])).to eq(a)
    expect(pick(candidates: [ a, b ], seen: encounters.merge([ b.concept, b.bucket ] => today - 50))).to eq(b)
  end
end
