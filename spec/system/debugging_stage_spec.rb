require "rails_helper"

# Revealing a stage moves the frozen answer and inserts server-rendered HTML through a Stimulus controller, which only a real browser runs.
RSpec.describe "Working through a Debugging case's stages", type: :system do
  let(:case_data) { FakeService::Debugging::DUPLICATE_CHARGE }

  def create_debugging_set(user)
    result = ProblemSetIngest.call({ "debugging" => case_data.deep_dup }, language: "ruby_rails", expected_keys: [ "debugging" ],
      daily: [ ExerciseSection::Debugging ], pitched_at: { "debugging" => "mid_level" })
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails", problem_set: result.problem_set,
      section_order: [ "debugging" ], plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
  end

  def answer_field = find("textarea[data-field='debugging']")

  it "freezes each stage, shows the next one, and keeps both across a reload" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      create_debugging_set(user)
      stage_two = case_data.dig("answer_key", "stages", 0, "evidence")
      stage_three = case_data.dig("answer_key", "stages", 1, "evidence")
      visit_as(user)
      wait_for_js

      expect(page).to have_text("Stage 1 of 3")
      expect(page).not_to have_text(stage_two)
      answer_field.fill_in(with: "A retry or a double click. I'd read the job log first.")
      click_button "Lock in this answer and see the next stage"

      expect(page).to have_text(stage_two)
      expect(page).to have_text("A retry or a double click. I'd read the job log first.")
      expect(page).not_to have_text(stage_three)
      expect(answer_field.value).to eq("")
      expect(answer_field["data-stage"]).to eq("2")

      answer_field.fill_in(with: "The retry charged again; the double click is ruled out.")
      wait_for { user.daily_responses.reload.first&.answers&.dig("debugging") == "The retry charged again; the double click is ruled out." }

      visit root_path
      wait_for_js
      expect(page).to have_text(stage_two)
      expect(page).to have_text("A retry or a double click. I'd read the job log first.")
      expect(answer_field.value).to eq("The retry charged again; the double click is ruled out.")

      click_button "Lock in this answer and see the next stage"
      expect(page).to have_text(stage_three)
      expect(page).to have_no_button("Lock in this answer and see the next stage")
      expect(user.daily_responses.reload.sole.frozen_debugging_stage_count("debugging")).to eq(2)
    end
  end
end
