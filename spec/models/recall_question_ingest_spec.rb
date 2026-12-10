require "rails_helper"

RSpec.describe RecallQuestionIngest do
  let(:objective) do
    Struct.new(:concept, :bucket, :purpose, keyword_init: true).new(concept: "n_plus_one", bucket: "ruby_rails", purpose: "reinforcement")
  end
  let(:question_id) { SecureRandom.uuid }
  let(:reply) do
    { "stem" => "A page lists 50 posts and shows each author's name. What makes the query count grow with the list?",
      "correct_answer" => "Loading each author separately inside the loop",
      "distractors" => [ "Sorting the posts in Ruby", "Rendering the names in a partial" ],
      "explanation" => "Each unloaded association read runs its own query, so 50 posts mean 50 extra queries." }
  end

  def ingest(value = reply, random: Random.new(1))
    described_class.call(value, objective: objective, question_id: question_id, random: random)
  end

  it "sets the concept, bucket and purpose from the objective, never from the reply" do
    payload = ingest(reply.merge("concept" => "callbacks"))
    expect(payload).to be_nil

    payload = ingest
    expect(payload).to include("schema_version" => 1, "concept" => "n_plus_one", "bucket" => "ruby_rails", "purpose" => "reinforcement",
      "stem" => reply["stem"], "explanation" => reply["explanation"])
    expect(RecallGeneratedQuestion.load(id: question_id, version: 1, payload: payload)).to be_present
  end

  it "shuffles the choices on the server and assigns ids a to d in display order" do
    orders = Array.new(20) { |seed| ingest(random: Random.new(seed)).fetch("choices") }
    expect(orders.map { |choices| choices.pluck("id") }.uniq).to eq([ %w[a b c] ])
    expect(orders.map { |choices| choices.pluck("text") }.uniq.size).to be > 1

    orders.each_with_index do |choices, seed|
      correct = ingest(random: Random.new(seed)).fetch("correct_choice_id")
      expect(choices.find { |choice| choice["id"] == correct }["text"]).to eq(reply["correct_answer"])
    end
  end

  {
    "a reply that is not an object" => [ "stem" ],
    "a missing explanation" => { "explanation" => nil },
    "too few distractors" => { "distractors" => [ "Only one" ] },
    "too many distractors" => { "distractors" => %w[one two three four] },
    "a non-text distractor" => { "distractors" => [ "Sorting the posts in Ruby", 3 ] },
    "a duplicate choice" => { "distractors" => [ "Sorting the posts in Ruby", "loading each author separately inside the loop " ] },
    "an overlong stem" => { "stem" => "x" * (RecallGeneratedQuestion::STEM_LIMIT + 1) },
    "an extra field" => { "correct_choice_id" => "a" }
  }.each do |label, change|
    it "refuses #{label}" do
      expect(ingest(change.is_a?(Hash) ? reply.merge(change) : change)).to be_nil
    end
  end

  it "refuses a stem that already contains the correct answer" do
    leaked = reply.merge("stem" => "Is it Loading each author separately inside the loop that makes the query count grow?")
    expect(ingest(leaked)).to be_nil
  end
end
