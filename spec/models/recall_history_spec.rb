require "rails_helper"

RSpec.describe RecallHistory, type: :model do
  let(:user) { create_fake_provider_user.tap { |owner| owner.update!(time_zone: "Pacific/Auckland") } }

  def shown_recall(date)
    exercise = user.daily_exercises.create!(date: date, language: "ruby_rails", generated_at: Time.current,
      section_order: [ "code_review" ], problem_set: { "code_review" => { "question" => "Why?", "concept" => "open_closed" } })
    user.daily_recalls.create!(daily_exercise: exercise, date: date, draft_scope: exercise.draft_scope,
      manifest_revision: exercise.manifest_revision, question_id: "ruby-example", question_version: 1,
      selected_at: Time.current, exposed_at: Time.current)
  end

  it "reads shown recalls before today in the learner's own zone, whatever zone the caller runs in" do
    travel_to(Time.utc(2026, 12, 10, 12)) do
      shown_recall(Date.new(2026, 12, 10))
      shown_recall(Date.new(2026, 12, 11))

      history = Time.use_zone("UTC") { described_class.for(user) }

      expect(history.map { |entry| entry[:date] }).to eq([ Date.new(2026, 12, 10) ])
    end
  end

  it "bounds the history by its limit, newest first" do
    travel_to(Time.utc(2026, 12, 10, 12)) do
      [ 3, 2, 5 ].each { |days| shown_recall(Date.new(2026, 12, 11) - days) }

      expect(described_class.for(user, limit: 2).map { |entry| entry[:date] }).to eq([ Date.new(2026, 12, 9), Date.new(2026, 12, 8) ])
    end
  end
end
