require "rails_helper"

RSpec.describe "Autosave replies across an appended exercise", type: :system do
  let(:user) { create_fake_provider_user }

  around { |example| travel_to(a_weekday + 12.hours) { example.run } }

  before do
    visit_with_existing_set(user, keys: %w[pattern])
    fill_in_answer("pattern", "Keep the calculation separate.")
    rate_section("pattern")
    wait_for_answers_settled
    page.execute_script(<<~JS)
      const originalFetch = window.fetch;
      window.answerSaves = [];
      window.readinessChecks = [];
      window.fetch = async (url, options) => {
        if (new URL(url, location.href).pathname === '/responses/readiness') window.readinessChecks.push(JSON.parse(options.body));
        if (!String(url).endsWith('/responses') || options?.method !== 'POST') return originalFetch(url, options);
        window.answerSaves.push(JSON.parse(options.body));
        const result = await originalFetch(url, options);
        if (window.answerSaves.length !== 1) return result;
        window.heldAnswerReply = await result.clone().json();
        return new Promise(resolve => { window.releaseAnswerReply = () => resolve(result); });
      };
    JS
    fill_in_answer("pattern", "Keep the calculation separate from its cache.")
    wait_for_js_condition("typeof window.releaseAnswerReply === 'function'")
    expect(page.evaluate_script("window.heldAnswerReply.manifest_revision")).to eq(1)
    exercise = user.daily_exercises.sole
    exercise.update!(problem_set: exercise.problem_set.merge("code_review" => FakeService::EXERCISE_PROBLEM_SET.fetch("code_review")),
      section_order: %w[pattern code_review])
    response = user.daily_responses.sole
    response.update!(answers: response.answers.merge("code_review" => "Move the query outside the loop."),
      section_ratings: response.section_ratings.merge("code_review" => "right_level"))
    page.execute_script('window.dispatchEvent(new Event("focus"))')
    expect(page).to have_css('[data-section-fold="code_review"]')
    expect(page).to have_css('[data-hint-for="pattern"] > details.hint')
    expect(page).to have_css('[data-hint-for="code_review"] > details.hint')
    expect(page).to have_button("Submit answers", disabled: true)
  end

  it "keeps the newer card answered and refreshes the expanded form after an older reply" do
    page.execute_script("window.releaseAnswerReply()")
    wait_for_js_condition("!window.CodeGymSaveStatus.pending()")

    expect(page).to have_css('[data-hint-for="pattern"] > details.hint')
    expect(page).to have_css('[data-hint-for="code_review"] > details.hint')
    expect(find('textarea[data-field="code_review"]').value).to eq("Move the query outside the loop.")
    wait_for_answers_settled
    expect_ready_to_submit
    saves = page.evaluate_script("window.answerSaves")
    expect(saves.size).to eq(1)
    expect(page.evaluate_script("window.readinessChecks").last.fetch("response")).to include("manifest_revision" => 2,
      "answers" => { "pattern" => "Keep the calculation separate from its cache.", "code_review" => "Move the query outside the loop." },
      "section_ratings" => { "pattern" => "right_level", "code_review" => "right_level" })
  end

  it "preserves a different local copy written while read-only confirmation is in flight" do
    page.execute_script(<<~JS)
      const savedFetch = window.fetch;
      window.fetch = async (url, options) => {
        const result = await savedFetch(url, options);
        if (new URL(url, location.href).pathname !== '/responses/readiness') return result;
        return new Promise(resolve => { window.releaseReadiness = () => resolve(result); });
      };
      window.releaseAnswerReply();
    JS
    wait_for_js_condition("typeof window.releaseReadiness === 'function'")
    page.execute_script(<<~JS)
      const form = document.querySelector('[data-controller~="answer-form"]');
      const controller = window.Stimulus.getControllerForElementAndIdentifier(form, 'answer-form');
      const snapshot = controller.onScreen();
      snapshot.answers.pattern = 'Newer unsaved work from another tab.';
      controller.draft.store(snapshot);
      window.releaseReadiness();
    JS
    expect_ready_to_submit
    expect(page.evaluate_script(stored_draft_js).fetch("answers")).to include("pattern" => "Newer unsaved work from another tab.")
    expect(user.daily_responses.sole.answers).to include("pattern" => "Keep the calculation separate from its cache.")
    expect(page.evaluate_script("window.answerSaves.length")).to eq(1)
  end

  it "restores an offline edit made after read-only confirmation of the expanded draft" do
    page.execute_script("window.releaseAnswerReply()")
    expect_ready_to_submit
    break_the_network
    later = "Keep this offline edit after the card was added."
    fill_in_answer("pattern", later)
    wait_for_js_condition("#{stored_draft_js}?.answers?.pattern === #{later.to_json}")

    visit root_path
    wait_for_js

    expect(find('textarea[data-field="pattern"]').value).to eq(later)
    wait_for_answers_settled
    expect(user.daily_responses.sole.answers).to include("pattern" => later,
      "code_review" => "Move the query outside the loop.")
  end

  %w[scheduled queued].each do |pending|
    it "keeps a #{pending} newer edit without sending an extra refresh" do
      page.execute_script(<<~JS)
        const element = document.querySelector('[data-controller~="answer-form"]');
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "answer-form");
        const area = document.querySelector('textarea[data-field="pattern"]');
        area.value = "Keep this newer explanation.";
        area.dispatchEvent(new Event("input", { bubbles: true }));
        if (#{pending == "queued"}) controller.sendSave();
        window.releaseAnswerReply();
      JS
      wait_for_answers_settled
      expect_ready_to_submit

      expect(page).to have_css('[data-hint-for="pattern"] > details.hint')
      expect(page).to have_css('[data-hint-for="code_review"] > details.hint')
      expect(page.evaluate_script("window.answerSaves.length")).to eq(2)
      expect(user.daily_responses.sole.answers).to include("pattern" => "Keep this newer explanation.",
        "code_review" => "Move the query outside the loop.")
    end
  end

  it "does not refresh or replace answer state while the form is inert" do
    page.execute_script(<<~JS)
      document.querySelector('[data-answer-form-target="form"]').inert = true;
      window.releaseAnswerReply();
    JS
    wait_for_js_condition("!window.CodeGymSaveStatus.pending()")

    expect(page).to have_css('[data-hint-for="pattern"] > details.hint')
    expect(page).to have_css('[data-hint-for="code_review"] > details.hint')
    expect(page.evaluate_script("window.answerSaves.length")).to eq(1)
  end
end
