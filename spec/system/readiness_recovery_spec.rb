require "rails_helper"

RSpec.describe "Readiness recovery", type: :system do
  let(:user) { create_fake_provider_user }

  around { |example| travel_to(a_weekday + 12.hours) { example.run } }

  before do
    exercise = create_existing_set(user, keys: %w[code_review])
    user.daily_responses.create!(daily_exercise: exercise, date: Date.current,
      answers: { "code_review" => "The original answer." }, section_ratings: { "code_review" => "right_level" })
    visit_as(user)
    wait_for_js
    expect_ready_to_submit
  end

  [ 500, 429 ].each do |status|
    it "retries one transient #{status} save without another edit" do
      fail_answer_saves(status, 1)
      fill_in_answer("code_review", "The updated answer.")
      expect_ready_to_submit
      expect(page.evaluate_script("window.answerAttempts")).to eq(2)
      expect(user.daily_responses.sole.answers.fetch("code_review")).to eq("The updated answer.")
    end
  end

  it "stops after one retry and offers an explicit retry" do
    fail_answer_saves(503, 2)
    fill_in_answer("code_review", "The updated answer.")
    expect(page).to have_button("Retry saving")
    expect(page.evaluate_script("window.answerAttempts")).to eq(2)
    expect(page).to have_button("Submit answers", disabled: true)
    click_button "Retry saving"
    expect_ready_to_submit
    expect(page.evaluate_script("window.answerAttempts")).to eq(3)
  end

  [ 422, 409 ].each do |status|
    it "does not automatically retry a #{status} refusal" do
      fail_answer_saves(status, 1)
      fill_in_answer("code_review", "The updated answer.")
      expect(page).to have_button("Retry saving")
      expect(page.evaluate_script("window.answerAttempts")).to eq(1)
      expect(page).to have_button("Submit answers", disabled: true)
    end
  end

  it "supersedes the retry when a newer edit is saved" do
    fail_answer_saves(500, 1)
    fill_in_answer("code_review", "The failed edit.")
    wait_for_retry
    fill_in_answer("code_review", "A newer edit.")
    expect_ready_to_submit
    expect(page.evaluate_script("window.answerAttempts")).to eq(2)
    expect(user.daily_responses.sole.answers.fetch("code_review")).to eq("A newer edit.")
  end

  [ :stale, :disconnected ].each do |state|
    it "cancels the pending retry when the form becomes #{state}" do
      fail_answer_saves(500, 1)
      fill_in_answer("code_review", "The failed edit.")
      page.driver.with_playwright_page { |pw| pw.keyboard.press("Tab") }
      wait_for_retry
      page.execute_script(<<~JS)
        const element = document.querySelector('[data-controller~="answer-form"]');
        window.heldForm = window.Stimulus.getControllerForElementAndIdentifier(element, 'answer-form');
        if ('#{state}' === 'stale') window.dispatchEvent(new Event('code-gym:stale-practice'));
        else element.remove();
      JS
      wait_for_js_condition("window.heldForm.recoveryTimer === null")
      expect(page.evaluate_script("window.answerAttempts")).to eq(1)
      expect(user.daily_responses.sole.answers.fetch("code_review")).to eq("The original answer.")
    end
  end

  def wait_for_retry
    wait_for_js_condition(<<~JS.squish)
      window.Stimulus.getControllerForElementAndIdentifier(
        document.querySelector('[data-controller~="answer-form"]'), 'answer-form').recoveryTimer != null
    JS
  end

  def fail_answer_saves(status, count)
    page.execute_script(<<~JS)
      const originalFetch = window.fetch;
      window.answerAttempts = 0;
      window.fetch = (url, options) => {
        if (new URL(url, location.href).pathname === '/responses' && options?.method === 'POST') {
          window.answerAttempts++;
          if (window.answerAttempts <= #{count}) return Promise.resolve(new Response(JSON.stringify({ error: 'Temporary save failure' }),
            { status: #{status}, headers: { 'Content-Type': 'application/json' } }));
        }
        return originalFetch(url, options);
      };
    JS
  end
end
