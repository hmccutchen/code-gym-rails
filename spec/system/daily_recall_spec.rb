require "rails_helper"

RSpec.describe "Optional daily recall", type: :system do
  let(:user) { create_fake_provider_user }

  around { |example| travel_to(a_weekday + 12.hours) { example.run } }

  before { create_existing_set(user, keys: %w[code_review]) }

  def recall_transport(hold: false, fail_completion: false)
    page.driver.with_playwright_page do |pw|
      pw.add_init_script(script: <<~JS)
        const originalFetch = window.fetch;
        window.recallWrites = [];
        window.recallOffers = 0;
        window.fetch = (url, options) => {
          const path = new URL(url, location.href).pathname;
          if (path === '/daily_recall/offer') {
            window.recallOffers++;
            const reply = () => new Response(JSON.stringify({ status: 'offered', recall: {
              id: 41, date: '#{Date.current}', question: { id: 'sample', version: 1,
                stem: 'Which operation preserves the original collection?', choices: [
                  { id: 'copy', text: 'Build a separate collection' }, { id: 'replace', text: 'Replace its elements' },
                  { id: 'delete', text: 'Delete its first element' }] } } }),
              { status: 200, headers: { 'Content-Type': 'application/json' } });
            if (#{hold}) return new Promise(resolve => window.releaseRecall = () => resolve(reply()));
            return Promise.resolve(reply());
          }
          if (path === '/daily_recall') {
            const body = JSON.parse(options.body);
            window.recallWrites.push(body);
            if (#{fail_completion}) return Promise.resolve(new Response(JSON.stringify({ status: 'error', error: 'Recall unavailable' }),
              { status: 503, headers: { 'Content-Type': 'application/json' } }));
            return Promise.resolve(new Response(JSON.stringify({ status: body.status, result: body.status === 'answered' ? 'correct' : null,
              explanation: body.status === 'skipped' ? null : 'A separate collection leaves the original unchanged.' }),
              { status: 200, headers: { 'Content-Type': 'application/json' } }));
          }
          return originalFetch(url, options);
        };
      JS
    end
  end

  it "offers one compact question and only displays feedback after an answer" do
    recall_transport
    visit_as(user)
    wait_for_js
    expect(page).to have_text("Which operation preserves the original collection?")
    expect(page.html).not_to include("A separate collection leaves the original unchanged.")
    expect(page).to have_css('#gym-form textarea[data-field="code_review"]')
    find_button("Build a separate collection").send_keys(:enter)
    expect(page).to have_text("A separate collection leaves the original unchanged.")
    expect(page).to have_no_button("Build a separate collection")
    expect(page.evaluate_script("window.recallWrites")).to include(hash_including("status" => "answered", "choice_id" => "copy"))
  end

  it "allows uncertainty and gives concise feedback without requiring an answer" do
    recall_transport
    visit_as(user)
    click_button "I'm not sure"
    expect(page).to have_text("A separate collection leaves the original unchanged.")
    expect(page.evaluate_script("window.recallWrites")).to include(hash_including("status" => "uncertain"))
  end

  it "skips immediately and does not reveal feedback" do
    recall_transport
    visit_as(user)
    click_button "Skip recall"
    expect(page).to have_no_css('.daily-recall:not([hidden])')
    expect(page).to have_no_text("A separate collection leaves the original unchanged.")
    expect(page.evaluate_script("window.recallWrites")).to include(hash_including("status" => "skipped"))
  end

  it "does not interrupt practice with a delayed offer" do
    recall_transport(hold: true)
    visit_as(user)
    wait_for_js_condition("typeof window.releaseRecall === 'function'")
    fill_in_answer("code_review", "Move the query outside the loop.")
    page.execute_script("window.releaseRecall()")
    wait_for_js_condition("window.recallWrites.length === 1")
    expect(page).to have_no_css('.daily-recall:not([hidden])')
    expect(page.evaluate_script("window.recallWrites[0].status")).to eq("skipped")
    rate_section("code_review")
    expect_ready_to_submit
    expect(page.evaluate_script("window.recallWrites.length")).to eq(1)
  end

  it "does not offer a question after typing before the recall controller connects" do
    recall_transport
    held = false
    allow_any_instance_of(Propshaft::Server).to receive(:call).and_wrap_original do |original, env|
      wait_for { !held } if env["PATH_INFO"].to_s.include?("daily_recall_controller")
      status, headers, body = original.call(env)
      headers["cache-control"] = "no-store"
      [ status, headers, body ]
    end
    visit_as(user)
    expect(page).to have_text("Which operation preserves the original collection?")
    held = true
    page.driver.with_playwright_page do |pw|
      pw.goto(page.current_url, waitUntil: "commit")
    end
    fill_in_answer("code_review", "Keep the query outside the loop.")
    held = false
    wait_for_js
    expect(page).to have_no_css('.daily-recall:not([hidden])')
    expect(page.evaluate_script("window.recallOffers")).to eq(0)
  ensure
    held = false
  end

  it "does not offer recall while a restored rating-only draft is saving" do
    recall_transport
    gate = { open: true }
    allow_any_instance_of(ResponsesController).to receive(:create).and_wrap_original do |original, *args|
      wait_for { gate[:open] }
      original.call(*args)
    end
    visit_as(user)
    wait_for_js
    page.execute_script(<<~JS)
      const form = document.querySelector('[data-answer-form-draft-token-value]').dataset;
      const answers = {};
      document.querySelectorAll('textarea[data-field]').forEach(area => answers[area.dataset.field] = area.defaultValue);
      localStorage.setItem(#{draft_key_js}, JSON.stringify({ token: form.answerFormDraftTokenValue,
        scope: form.answerFormDraftScopeValue, answers: answers, ratings: { code_review: 'right_level' } }));
    JS
    gate[:open] = false
    visit root_path
    wait_for_js
    expect(page).to have_css('button[data-rating-for="code_review"][aria-pressed="true"]')
    expect(page.evaluate_script("window.CodeGymSaveStatus.unsaved()")).to be(true)
    expect(page.evaluate_script("window.recallOffers")).to eq(0)
    expect(page).to have_no_css('.daily-recall:not([hidden])')
  ensure
    gate[:open] = true
  end

  it "allows submission promptly while the optional recall module is held", with_csrf: true do
    held = false
    allow_any_instance_of(Propshaft::Server).to receive(:call).and_wrap_original do |original, env|
      wait_for { !held } if env["PATH_INFO"].to_s.include?("daily_recall_controller")
      status, headers, body = original.call(env)
      headers["cache-control"] = "no-store"
      [ status, headers, body ]
    end
    exercise = user.daily_exercises.sole
    exercise.create_daily_response!(user: user, date: exercise.date,
      answers: { "code_review" => "Move the query outside the loop." }, section_ratings: { "code_review" => "right_level" })
    visit_as(user)
    expect_ready_to_submit
    held = true
    page.driver.with_playwright_page do |pw|
      # Keep the connection deadline from hiding a recall dependency; normal timers and shared waits still run.
      pw.add_init_script(script: <<~JS)
        window.restorePerformanceClock = () => delete performance.now;
        const started = performance.now();
        performance.now = () => started;
      JS
      pw.goto(page.current_url, waitUntil: "commit")
    end
    wait_for_js_condition("document.documentElement.dataset.jsReady === 'true'")
    expect(page).to have_button(I18n.t("dashboard.exercise.submit"), disabled: false)
    click_button I18n.t("dashboard.exercise.submit")
    wait_for { exercise.daily_response.reload.submitted_at.present? }
  ensure
    held = false
    page.driver.with_playwright_page { |pw| pw.evaluate("window.restorePerformanceClock?.()") }
  end

  it "keeps practice usable when recall cannot be saved" do
    recall_transport(fail_completion: true)
    visit_as(user)
    click_button "I'm not sure"
    expect(page).to have_text("Recall unavailable")
    fill_in_answer("code_review", "Move the query outside the loop.")
    rate_section("code_review")
    expect_ready_to_submit
    expect(page).to have_no_css('.daily-recall:not([hidden])')
    expect(page.evaluate_script("window.CodeGymSaveStatus.unsaved()")).to be(false)
  end
end
