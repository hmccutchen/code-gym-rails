require "rails_helper"

RSpec.describe DailyResponse, "section aids" do
  include AuthHelpers

  let(:user) { create_user_with_key }
  let(:exercise) do
    DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[pattern], problem_set: { "pattern" => { "question" => "Explain the pattern." } })
  end
  let(:response) { described_class.create!(user: user, daily_exercise: exercise, date: exercise.date, answers: { "pattern" => "An answer" }) }

  it "merges a draft's aids for its active sections only" do
    response.merge_draft_aids({ "pattern" => %w[hint], "challenge" => %w[reference] })
    response.save!

    expect(response.reload.section_aids).to eq("sections" => { "pattern" => { "hint" => true } })
    expect(response.section_aids_record).not_to be_recorded
  end

  it "records the Duck counts and the record flag at submit, for active sections only" do
    response.merge_draft_aids({ "pattern" => %w[reference] })
    response.submitted_at = Time.current
    response.record_aids_on_submit({ "pattern" => { "duck_turns" => 2, "duck_cleared" => 1 },
                                     "challenge" => { "duck_turns" => 1, "duck_cleared" => 0 } })
    response.save!

    expect(response.reload.section_aids).to eq(
      "sections" => { "pattern" => { "reference" => true, "duck_turns" => 2, "duck_cleared" => 1 } }, "recorded" => true
    )
  end

  it "changes nothing once the response is stored as submitted" do
    response.update!(submitted_at: Time.current, section_aids: { "sections" => {}, "recorded" => true })

    response.merge_draft_aids({ "pattern" => %w[hint] })
    response.record_aids_on_submit({ "pattern" => { "duck_turns" => 3, "duck_cleared" => 0 } })

    expect(response.section_aids).to eq("sections" => {}, "recorded" => true)
    expect(response).not_to be_changed
  end

  it "reads an old submitted row with no record as unrecorded" do
    response.update!(submitted_at: Time.current)

    expect(response.section_aids_record).not_to be_recorded
  end
end
