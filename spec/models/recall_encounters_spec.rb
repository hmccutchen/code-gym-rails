require "rails_helper"

RSpec.describe RecallEncounters, type: :model do
  let(:user) { create_fake_provider_user }

  around { |example| Time.use_zone(User::DEFAULT_TIME_ZONE) { travel_to(Time.zone.local(2026, 12, 10, 12)) { example.run } } }

  def answered(date, concept: "open_closed", answer: "Use an extension point.", submitted_at: date.in_time_zone.noon)
    exercise = user.daily_exercises.create!(date: date, language: "ruby_rails", generated_at: Time.current,
      section_order: [ "code_review" ], problem_set: { "code_review" => { "question" => "Why?", "concept" => concept } })
    exercise.create_daily_response!(user: user, date: date, answers: { "code_review" => answer },
      concept_tags: { "code_review" => concept }, submitted_at: submitted_at)
  end

  it "maps each answered concept and bucket to its earliest submitted date before today" do
    answered(Date.current - 2)
    answered(Date.current - 5)
    answered(Date.current - 3, concept: "callbacks", answer: "")
    answered(Date.current, concept: "callbacks")
    answered(Date.current - 1, concept: "callbacks", submitted_at: nil)

    expect(described_class.for(user, limit: 10)).to eq([ "open_closed", "ruby_rails" ] => Date.current - 5)
  end

  it "counts days before today in the learner's own zone, whatever zone the caller runs in" do
    user.update!(time_zone: "Pacific/Auckland")
    answered(Date.new(2026, 12, 10), submitted_at: Time.utc(2026, 12, 10, 9))

    encounters = Time.use_zone("UTC") { described_class.for(user, limit: 10) }

    expect(encounters).to eq([ "open_closed", "ruby_rails" ] => Date.new(2026, 12, 10))
  end

  it "reads only the most recent responses up to the limit" do
    answered(Date.current - 2)
    answered(Date.current - 5, concept: "callbacks")

    expect(described_class.for(user, limit: 1)).to eq([ "open_closed", "ruby_rails" ] => Date.current - 2)
  end

  it "bounds the read by its own limit, apart from the recall history's" do
    answered(Date.current - 2)
    answered(Date.current - 5, concept: "callbacks")
    stub_const("RecallEncounters::LIMIT", 1)
    stub_const("RecallHistory::LIMIT", 5)

    expect(described_class.for(user)).to eq([ "open_closed", "ruby_rails" ] => Date.current - 2)
  end
end
