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

  describe "the first touch on practice at phone width" do
    let(:summary) { %([data-controller~="answer-form"] summary) }
    let(:rating) { %(button[data-rating-for="code_review"][data-rating="right_level"]) }

    # Not every browser keeps a scroll anchor, so the page must hold the control in place itself.
    def show_recall(scroll_anchoring: false, fail_completion: false)
      recall_transport(fail_completion: fail_completion)
      resize(390, height: 844)
      visit_as(user)
      expect(page).to have_text("Which operation preserves the original collection?")
      # Mermaid measures a diagram in a tall node at the end of the page, so a position taken mid-render shifts later.
      expect(page).to have_no_css(".mermaid-diagram:empty", visible: :all)
      page.execute_script("document.documentElement.style.overflowAnchor = 'none'") unless scroll_anchoring
    end

    def scroll_target_to(selector, from_top:)
      page.evaluate_script(<<~JS)
        (() => {
          const target = document.querySelector('#{selector}'), root = document.documentElement;
          const card = document.querySelector(".daily-recall"), maxScroll = root.scrollHeight - innerHeight;
          const wanted = target.getBoundingClientRect().top + scrollY - #{from_top};
          scrollTo({ top: Math.min(wanted, maxScroll - 150), behavior: "instant" });
          const cardSpace = card.offsetHeight + parseFloat(getComputedStyle(card).marginBottom);
          return { room_to_keep: scrollY >= cardSpace, short_of_end: scrollY <= maxScroll - 100,
                   top: target.getBoundingClientRect().top };
        })()
      JS
    end

    def two_frames(pw)
      pw.evaluate("new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))")
    end

    def mouse_press(selector, button: "left")
      page.driver.with_playwright_page do |pw|
        box = pw.locator(selector).first.bounding_box
        pw.mouse.move(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
        pw.mouse.down(button: button)
        two_frames(pw)
        yield if block_given?
        pw.mouse.up(button: button)
      end
    end

    def touch(type, x: nil, y: nil)
      points = x ? [ { x: x, y: y } ] : []
      cdp_session.send_message("Input.dispatchTouchEvent", params: { type: type, touchPoints: points })
    end

    def touch_tap(selector)
      box = rect(selector)
      x, y = box["left"] + box["width"] / 2, box["top"] + box["height"] / 2
      touch("touchStart", x: x, y: y)
      page.driver.with_playwright_page { |pw| two_frames(pw) }
      yield if block_given?
      touch("touchEnd")
    end

    def touch_pan(selector)
      box = rect(selector)
      x, y = box["left"] + box["width"] / 2, box["top"] + box["height"] / 2
      touch("touchStart", x: x, y: y)
      (1..8).each { |step| touch("touchMove", x: x, y: y - step * 30) }
      touch("touchEnd")
    end

    def card_state
      page.evaluate_script(<<~JS)
        (() => {
          const card = document.querySelector(".daily-recall");
          return { collapsed: card.hidden, visible: getComputedStyle(card).visibility === "visible" };
        })()
      JS
    end

    def recall_statuses
      page.evaluate_script("window.recallWrites.map(write => write.status)")
    end

    def expect_card_invisible_in_place(selector, top)
      expect(card_state).to eq("collapsed" => false, "visible" => false)
      expect(rect(selector)["top"]).to be_within(1).of(top)
    end

    def expect_one_skip_with_card_collapsed
      expect(page).to have_css(".daily-recall[hidden]", visible: :all)
      wait_for_js_condition("window.recallWrites.length === 1")
      expect(recall_statuses).to eq([ "skipped" ])
    end

    { "a mouse click" => :mouse_press, "a touch tap" => :touch_tap }.each do |way, press|
      it "presses a rating button with #{way}, hiding the card during the press and keeping the button in place" do
        show_recall
        start = scroll_target_to(rating, from_top: 422)
        expect(start).to include("room_to_keep" => true, "short_of_end" => true)
        public_send(press, rating) { expect_card_invisible_in_place(rating, start["top"]) }
        expect(page).to have_css(%(#{rating}[aria-pressed="true"]))
        expect_one_skip_with_card_collapsed
        expect(rect(rating)["top"]).to be_within(1).of(start["top"])
      end
    end

    it "keeps a rating button in place on a mouse click with scroll anchoring left on" do
      show_recall(scroll_anchoring: true)
      start = scroll_target_to(rating, from_top: 422)
      expect(start).to include("room_to_keep" => true, "short_of_end" => true)
      mouse_press(rating)
      expect(page).to have_css(%(#{rating}[aria-pressed="true"]))
      expect_one_skip_with_card_collapsed
      expect(rect(rating)["top"]).to be_within(1).of(start["top"])
    end

    it "collapses the card when a touch that starts on practice pans the page" do
      show_recall
      start = scroll_target_to(rating, from_top: 422)
      expect(start["room_to_keep"]).to be(true)
      page.execute_script(<<~JS)
        window.pointerCancels = 0;
        document.addEventListener("pointercancel", () => window.pointerCancels++, true);
      JS
      touch_pan(rating)
      expect_one_skip_with_card_collapsed
      expect(page.evaluate_script("window.pointerCancels")).to be > 0
      expect(page).to have_no_css(%(#{rating}[aria-pressed="true"]))
    end

    it "collapses the card on a right-click in practice and keeps the control in place" do
      show_recall
      start = scroll_target_to(rating, from_top: 422)
      expect(start).to include("room_to_keep" => true, "short_of_end" => true)
      mouse_press(rating, button: "right")
      expect_one_skip_with_card_collapsed
      expect(page).to have_no_css(%(#{rating}[aria-pressed="true"]))
      expect(rect(rating)["top"]).to be_within(1).of(start["top"])
    end

    it "keeps the card's error line during the press, so the first tap after a failed save stays in place" do
      show_recall(fail_completion: true)
      click_button "I'm not sure"
      expect(page).to have_text("Recall unavailable")
      start = scroll_target_to(rating, from_top: 422)
      expect(start).to include("room_to_keep" => true, "short_of_end" => true)
      mouse_press(rating) { expect_card_invisible_in_place(rating, start["top"]) }
      expect(page).to have_css(%(#{rating}[aria-pressed="true"]))
      expect(page).to have_css(".daily-recall[hidden]", visible: :all)
      wait_for_js_condition("window.recallWrites.length === 2")
      expect(recall_statuses).to eq(%w[uncertain skipped])
      expect(rect(rating)["top"]).to be_within(1).of(start["top"])
    end

    it "hides the card in place on a press of the disabled Submit button and collapses it on the next click" do
      submit = "#submit-answers"
      show_recall
      expect(page).to have_button(I18n.t("dashboard.exercise.submit"), disabled: true)
      page.execute_script(%(scrollTo({ top: document.documentElement.scrollHeight, behavior: "instant" })))
      start = rect(submit)["top"]
      mouse_press(submit)
      wait_for_js_condition("window.recallWrites.length === 1")
      expect_card_invisible_in_place(submit, start)
      later = scroll_target_to(rating, from_top: 422)
      mouse_press(rating)
      expect(page).to have_css(%(#{rating}[aria-pressed="true"]))
      expect_one_skip_with_card_collapsed
      expect(rect(rating)["top"]).to be_within(1).of(later["top"])
    end

    it "folds a section with one tap at the top of the page, with the section still where it was when the click arrives" do
      show_recall
      before = rect(summary)["top"]
      page.execute_script(<<~JS)
        window.addEventListener("click", (event) => window.summaryTopAtClick =
          event.target.closest("summary")?.getBoundingClientRect().top, { capture: true, once: true });
      JS
      mouse_press(summary)
      expect(page).to have_css("details.section:not([open])")
      expect(page.evaluate_script("window.summaryTopAtClick")).to be_within(1).of(before)
      expect_one_skip_with_card_collapsed
    end

    it "focuses the answer box with one tap and keeps it in place" do
      answer = %(textarea[data-field="code_review"])
      show_recall
      start = scroll_target_to(answer, from_top: 422)
      expect(start).to include("room_to_keep" => true, "short_of_end" => true)
      mouse_press(answer)
      expect_one_skip_with_card_collapsed
      expect(page.evaluate_script("document.activeElement.matches('#{answer}')")).to be(true)
      expect(rect(answer)["top"]).to be_within(1).of(start["top"])
    end

    it "keeps keyboard focus in place when tabbing from the card into practice" do
      show_recall
      start = scroll_target_to(summary, from_top: 100)
      expect(start["room_to_keep"]).to be(true)
      page.execute_script(%(document.querySelector('[data-action="daily-recall#uncertain"]').focus({ preventScroll: true })))
      page.driver.with_playwright_page { |pw| pw.keyboard.press("Tab") }
      expect_one_skip_with_card_collapsed
      expect(page.evaluate_script("document.activeElement === document.querySelector('#{summary}')")).to be(true)
      expect(rect(summary)["top"]).to be_within(1).of(start["top"])
    end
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
