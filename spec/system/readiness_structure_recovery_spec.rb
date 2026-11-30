require "rails_helper"

RSpec.describe "Read-only readiness reconciliation", type: :system, with_csrf: true do
  let(:user) { create_fake_provider_user }

  around { |example| travel_to(a_weekday + 12.hours) { example.run } }

  before do
    @exercise = create_existing_set(user, keys: %w[code_review])
    @saved_response = user.daily_responses.create!(daily_exercise: @exercise, date: Date.current,
      answers: { "code_review" => "The original answer." }, section_ratings: { "code_review" => "right_level" })
    visit_as(user)
    wait_for_js
    expect_ready_to_submit
  end

  it "does not let an older unrated Add reply pin readiness after a successful rating save" do
    rate_section("code_review")
    wait_for_answers_settled
    append_pattern
    page.execute_script(<<~JS)
      const originalFetch = window.fetch;
      window.additionReads = 0;
      window.answerPosts = 0;
      window.fetch = (url, options) => {
        const path = new URL(url, location.href).pathname;
        if (path === '/responses' && options?.method === 'POST') window.answerPosts++;
        if (path !== '/exercise_additions' || options?.method === 'POST') return originalFetch(url, options);
        window.additionReads++;
        if (window.additionReads === 1) return originalFetch(url, options).then(result => new Promise(resolve => {
          window.releaseOldStructure = () => resolve(result);
        }));
        return new Promise(resolve => { window.releaseNewStructure = () => resolve(originalFetch(url, options)); });
      };
      window.dispatchEvent(new Event('focus'));
    JS
    wait_for_js_condition("typeof window.releaseOldStructure === 'function'")
    rate_section("code_review")
    wait_for_answers_settled
    wait_for_js_condition("typeof window.releaseNewStructure === 'function'")
    page.execute_script("window.releaseOldStructure(); window.releaseNewStructure()")
    expect(page).to have_css('[data-section-fold="pattern"]')
    expect_ready_to_submit
    expect(page.evaluate_script("window.answerPosts")).to eq(1)
  end

  [ :failed, :missing_card ].each do |failure|
    it "retries a #{failure} structural reply once without posting old answers" do
      append_pattern
      page.execute_script(<<~JS)
        const originalFetch = window.fetch;
        window.additionReads = 0;
        window.answerPosts = 0;
        window.fetch = async (url, options) => {
          const path = new URL(url, location.href).pathname;
          if (path === '/responses' && options?.method === 'POST') window.answerPosts++;
          if (path !== '/exercise_additions' || options?.method === 'POST') return originalFetch(url, options);
          window.additionReads++;
          if (window.additionReads > 1) return originalFetch(url, options);
          if ('#{failure}' === 'failed') return new Response(JSON.stringify({ status: 'error', error: 'Temporary failure' }),
            { status: 503, headers: { 'Content-Type': 'application/json' } });
          const result = await originalFetch(url, options);
          const data = await result.json();
          data.cards = {};
          return new Response(JSON.stringify(data), { status: 200, headers: { 'Content-Type': 'application/json' } });
        };
        const form = document.querySelector('[data-controller~="answer-form"]');
        window.Stimulus.getControllerForElementAndIdentifier(form, 'answer-form').refreshAdditions();
      JS
      expect(page).to have_css('[data-section-fold="pattern"]')
      expect_ready_to_submit
      expect(page.evaluate_script("window.additionReads")).to eq(2)
      expect(page.evaluate_script("window.answerPosts")).to eq(0)
    end
  end

  it "clears a failed readiness check when a later edit saves and submits" do
    fail_requests_to("/responses/readiness")
    append_pattern
    page.execute_script('window.dispatchEvent(new Event("focus"))')
    expect(page).to have_button("Check readiness again")
    fill_in_answer("code_review", "A later local edit.")
    expect_ready_to_submit
    click_button "Submit answers"
    expect(page).to have_content("Review ready!")
    expect(@saved_response.reload).to be_submitted
  end

  [ :check, :save ].each do |recovery|
    it "clears a failed check when #{recovery} learns another tab submitted" do
      page.execute_script("window.fetchBeforeReadinessFailure = window.fetch")
      fail_requests_to("/responses/readiness")
      append_pattern
      page.execute_script('window.dispatchEvent(new Event("focus"))')
      expect(page).to have_button("Check readiness again")
      @saved_response.update!(submitted_at: Time.current)
      page.execute_script("window.fetch = window.fetchBeforeReadinessFailure")
      if recovery == :check
        click_button "Check readiness again"
      else
        fill_in_answer("code_review", "A local edit after the other tab submitted.")
      end
      expect(page).to have_css("[data-submitted-day]", visible: :all)
      expect(page).to have_no_css("#leave-held")
    end
  end

  def append_pattern
    @exercise.update!(problem_set: @exercise.problem_set.merge("pattern" => FakeService::EXERCISE_PROBLEM_SET.fetch("pattern")),
      section_order: %w[code_review pattern])
  end
end
