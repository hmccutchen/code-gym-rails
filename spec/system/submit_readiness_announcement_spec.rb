require "rails_helper"

RSpec.describe "Submit readiness announcements", type: :system, with_csrf: true do
  let(:user) { create_fake_provider_user }
  let(:saving) { I18n.t("dashboard.exercise.readiness_status.saving") }
  let(:ready) { I18n.t("dashboard.exercise.readiness_status.ready") }

  around { |example| travel_to(a_weekday) { example.run } }

  def announcer = find("#submit-readiness", visible: :all)

  def count_announcer_writes
    page.execute_script(<<~JS)
      window.announcerWrites = [];
      new MutationObserver(() => window.announcerWrites.push(document.getElementById("submit-readiness").textContent))
        .observe(document.getElementById("submit-readiness"), { childList: true, characterData: true, subtree: true });
    JS
  end

  context "with an empty set" do
    before { visit_with_existing_set(user, keys: %w[code_review]) }

    it "says once that answers are saving, then that they are ready, beside the Submit button" do
      within("#submit-row") { expect(page).to have_css("#submit-readiness[aria-live='polite']", visible: :all) }
      expect(announcer.text(:all)).to eq("")
      count_announcer_writes

      find('textarea[data-field="code_review"]').send_keys("Move the query ", "outside ", "the loop.")
      rate_section("code_review")

      expect(page).to have_button("Submit answers", disabled: false)
      expect(announcer).to have_text(ready, exact: true)
      expect(page.evaluate_script("window.announcerWrites")).to eq([ saving, ready ])
    end

    it "leaves the blocker to the nudge and stops saying it is saving once a save fails" do
      fill_in_answer("code_review", "Move the query outside the loop.")
      wait_for_answers_settled
      expect(page).to have_css("#rating-nudge", text: "Rate each section you answered to finish up.")
      expect(announcer.text(:all)).to eq("")

      fail_requests_to("/responses")
      rate_section("code_review")
      expect(announcer).to have_text(saving, exact: true)
      expect(page).to have_button(I18n.t("dashboard.exercise.retry_saving"))
      expect(announcer.text(:all)).to eq("")
      expect(page).to have_button("Submit answers", disabled: true)
    end

    it "says it is saving again when a new rating replaces Retry with another save" do
      fill_in_answer("code_review", "Move the query outside the loop.")
      wait_for_answers_settled
      fail_requests_to("/responses")
      rate_section("code_review")
      expect(page).to have_button(I18n.t("dashboard.exercise.retry_saving"))
      expect(announcer.text(:all)).to eq("")

      stub_fetch("/responses", "new Promise(() => {})")
      rate_section("code_review", value: "too_hard")

      expect(page).to have_no_button(I18n.t("dashboard.exercise.retry_saving"))
      expect(announcer).to have_text(saving, exact: true)
    end

    it "keeps Submit out of keyboard reach until ready, then submits from the keyboard" do
      expect(page.evaluate_script("document.getElementById('submit-answers').matches(':disabled')")).to be(true)

      fill_in_answer("code_review", "Move the query outside the loop.")
      rate_section("code_review")
      expect_ready_to_submit
      page.execute_script("document.getElementById('submit-answers').focus()")
      expect(page.evaluate_script("document.activeElement.id")).to eq("submit-answers")
      page.driver.with_playwright_page { |browser| browser.keyboard.press("Enter") }

      expect(page).to have_content("Review ready!")
      expect(user.daily_responses.sole).to be_submitted
    end
  end

  it "stays silent when a saved draft is already ready as the page loads" do
    exercise = create_existing_set(user, keys: %w[code_review])
    user.daily_responses.create!(daily_exercise: exercise, date: exercise.date,
      answers: { "code_review" => "Move the query outside the loop." }, section_ratings: { "code_review" => "right_level" })
    visit_as(user)
    wait_for_js

    expect_ready_to_submit
    expect(announcer.text(:all)).to eq("")
  end
end
