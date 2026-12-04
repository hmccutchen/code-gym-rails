require "rails_helper"

RSpec.describe "Historical learner notes", type: :system, with_csrf: true do
  it "submits saved answers without a note request and still displays the historical note after submission" do
    stub_env("LEARNER_NOTES" => "1")
    user = create_fake_provider_user
    user.update!(learner_notes_enabled: true)

    travel_to(a_weekday) do
      exercise = create_existing_set(user, keys: %w[code_review])
      note = user.learner_notes.create!(daily_exercise: exercise, body: "I missed the query in the loop.", question_key: "duck_turns:code_review")

      visit_as(user)
      wait_for_js
      expect(page).to have_no_css("#learner-note", visible: :all)

      stub_fetch("/learner_note", "(sessionStorage.setItem('testNoteSaveAttempted', '1'), new Promise(() => {}))")
      fill_in_answer("code_review", "Querying on each iteration makes repeated database calls.")
      rate_section("code_review")
      expect_ready_to_submit
      wait_for_answers_settled
      expect(exercise.daily_response.reload.answers["code_review"]).to include("repeated database calls")

      click_button I18n.t("dashboard.exercise.submit")

      expect(page).to have_css("#learner-note", text: note.body)
      expect(page).to have_no_css("#learner-note textarea", visible: :all)
      expect(page.evaluate_script("sessionStorage.getItem('testNoteSaveAttempted')")).to be_nil
      expect(exercise.daily_response.reload).to be_submitted
      expect(note.reload.body).to eq("I missed the query in the loop.")
    end
  end
end
