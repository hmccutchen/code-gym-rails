require "rails_helper"

RSpec.describe "Section aids storage migration" do
  let(:user) { User.create!(email: "section-aids@example.com") }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Explain the pattern." } })
  end

  def migrate(direction)
    require Rails.root.join("db/migrate/20261211120000_add_section_aids_to_daily_responses").to_s
    ActiveRecord::Migration.suppress_messages { AddSectionAidsToDailyResponses.new.migrate(direction) }
    DailyResponse.reset_column_information
  end

  it "gives every existing and new response no recorded aids, and keeps their answers through rollback" do
    migrate(:down)
    old = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, answers: { "pattern" => "An answer" })
    migrate(:up)

    expect(old.reload).to have_attributes(section_aids: {}, answers: { "pattern" => "An answer" })
    expect(DailyResponse.columns_hash.fetch("section_aids").null).to be(false)
    migrate(:down)
    expect(old.reload.answers).to eq("pattern" => "An answer")
    migrate(:up)
  ensure
    DailyResponse.reset_column_information
  end

  it "refuses rollback once a response records an aid" do
    response = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date)
    response.update_columns(section_aids: { "pattern" => { "hint" => true } })

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /help/)
    expect(response.reload.section_aids).to be_present
  end
end
