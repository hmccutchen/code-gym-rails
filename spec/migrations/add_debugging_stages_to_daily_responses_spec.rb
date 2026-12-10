require "rails_helper"

RSpec.describe "Debugging stage storage migration" do
  let(:user) { User.create!(email: "debugging-stages@example.com") }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Explain the pattern." } })
  end

  def migrate(direction)
    require Rails.root.join("db/migrate/20261210130100_add_debugging_stages_to_daily_responses").to_s
    ActiveRecord::Migration.suppress_messages { AddDebuggingStagesToDailyResponses.new.migrate(direction) }
    DailyResponse.reset_column_information
  end

  it "gives every existing and new response no frozen stages, and keeps their answers through rollback" do
    migrate(:down)
    old = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, answers: { "pattern" => "An answer" })
    migrate(:up)

    expect(old.reload).to have_attributes(debugging_stages: {}, answers: { "pattern" => "An answer" })
    expect(DailyResponse.columns_hash.fetch("debugging_stages").null).to be(false)
    migrate(:down)
    expect(old.reload.answers).to eq("pattern" => "An answer")
    migrate(:up)
  ensure
    DailyResponse.reset_column_information
  end

  it "refuses rollback once a response holds a frozen stage" do
    response = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date,
      debugging_stages: { "debugging" => [ { "answer" => "Check the retry", "frozen_at" => "2026-12-10T10:00:00Z" } ] })

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /Debugging stage/)
    expect(response.reload.debugging_stages).to be_present
  end
end
