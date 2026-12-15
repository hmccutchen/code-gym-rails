require "rails_helper"

# Revealing a stage places the server-rendered frozen and next stages through a Stimulus controller, which only a real browser runs.
RSpec.describe "Working through a Debugging case's stages", type: :system do
  let(:case_data) { FakeService::Debugging::DUPLICATE_CHARGE }

  def create_debugging_set(user, support_modes: {})
    result = ProblemSetIngest.call({ "debugging" => case_data.deep_dup }, language: "ruby_rails", expected_keys: [ "debugging" ],
      daily: [ ExerciseSection::Debugging ], pitched_at: { "debugging" => "mid_level" }, support_modes: support_modes)
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails", problem_set: result.problem_set,
      section_order: [ "debugging" ], plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
  end

  def answer_field = find("textarea[data-field='debugging']")

  def lock_in = click_button("Lock in this answer and see the next stage")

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

  it "shows a refused lock-in beside the button only, so answering, rating and submitting still starts the review" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      create_debugging_set(user)
      visit_as(user)
      wait_for_js

      lock_in
      expect(page).to have_css(".debugging-status", text: I18n.t("errors.responses.debugging_stage.blank"))
      expect(page).to have_css("#save-status", visible: :hidden)

      answer_field.fill_in(with: "A retry or a double click. I'd read the job log first.")
      rate_section("debugging")
      expect_ready_to_submit
      click_button "Submit answers"

      expect(page).to have_content("Review ready!")
      expect(user.daily_responses.reload.sole).to be_reviewed
    end
  end

  def hold_reveal_and_send_it_blank
    stub_fetch("/responses/debugging_stage", <<~JS)
      new Promise((resolve) => {
        const body = JSON.parse(options.body);
        body.answers[body.section] = "";
        window.__releaseReveal = () => resolve(passThrough(url, { ...options, body: JSON.stringify(body) }));
      })
    JS
  end

  it "keeps Submit off from the lock-in click until the page is saved again, even when the reveal is refused" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      create_debugging_set(user)
      visit_as(user)
      wait_for_js
      answer_field.fill_in(with: "A retry or a double click. I'd read the job log first.")
      rate_section("debugging")
      expect_ready_to_submit
      hold_reveal_and_send_it_blank

      lock_in
      expect(page).to have_button(I18n.t("dashboard.exercise.submit"), disabled: true)

      page.execute_script("window.__releaseReveal()")
      expect(page).to have_css(".debugging-status", text: I18n.t("errors.responses.debugging_stage.blank"))
      expect(answer_field["data-stage"]).to eq("1")
      expect_ready_to_submit
    end
  end

  it "shows the answer and the next-stage draft the server stored when another tab locked in the stage first" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      exercise = create_debugging_set(user)
      visit_as(user)
      wait_for_js
      row = user.daily_responses.find_or_create_by!(daily_exercise: exercise, date: exercise.date)
      row.freeze_debugging_stage!("debugging", stage: 1, answer: "The other tab's answer.", shown_scope: exercise.draft_scope)
      row.reload.update!(answers: { "debugging" => "The other tab's stage 2 draft." })

      page.execute_script("document.querySelector(\"textarea[data-field='debugging']\").value = \"This tab's different answer.\"")
      lock_in

      expect(page).to have_css(".debugging-stage .answer-display", text: "The other tab's answer.")
      expect(page).to have_no_text("This tab's different answer.")
      expect(answer_field["data-stage"]).to eq("2")
      wait_for_answers_settled
      expect(row.reload.answers["debugging"]).to eq("The other tab's stage 2 draft.")
      expect(answer_field.value).to eq("The other tab's stage 2 draft.")
    end
  end

  it "offers reload onto the server stage when this tab has fallen behind" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      exercise = create_debugging_set(user)
      visit_as(user)
      wait_for_js
      row = user.daily_responses.find_or_create_by!(daily_exercise: exercise, date: exercise.date)
      row.freeze_debugging_stage!("debugging", stage: 1, answer: "First.", shown_scope: exercise.draft_scope)
      row.reload.freeze_debugging_stage!("debugging", stage: 2, answer: "Second.", shown_scope: exercise.draft_scope)
      frozen_stages = row.reload.debugging_stages.deep_dup

      lock_in

      expect(page).to have_css("#stale-set-banner", text: I18n.t("dashboard.stale_set.newer"))
      expect(page).to have_css("#stale-set-banner", text: I18n.t("dashboard.stale_set.unsaved"))
      expect(page).to have_text("Stage 1 of 3")
      expect(answer_field["data-stage"]).to eq("1")
      expect(row.reload.debugging_stages).to eq(frozen_stages)
      expect(row.frozen_debugging_stages("debugging").pluck("answer")).to eq([ "First.", "Second." ])
      within("#stale-set-banner") { click_button I18n.t("dashboard.stale_set.reload_and_discard"), exact: true }

      expect(page).to have_text("Stage 3 of 3")
      expect(page).to have_css(".debugging-stage .answer-display", text: "Second.")
      expect(row.reload.debugging_stages).to eq(frozen_stages)
    end
  end

  describe "a Guided case" do
    let(:case_data) { FakeService::Debugging::GUIDED }
    let(:sub_prompts) { I18n.t("sections.debugging.guided.sub_prompts") }

    it "starts each stage with its questions in the answer field and shows its hint only once the stage is revealed" do
      travel_to(a_weekday) do
        user = create_fake_provider_user
        create_debugging_set(user, support_modes: { "debugging" => "guided" })
        stage_two_hint = case_data.dig("answer_key", "stages", 0, "hint")
        visit_as(user)
        wait_for_js

        expect(page).to have_text(case_data["hint"])
        expect(page).not_to have_text(stage_two_hint)
        expect(answer_field.value).to eq("#{sub_prompts[:first].join("\n\n\n")}\n")

        lock_in
        expect(page).to have_css(".debugging-status", text: I18n.t("errors.responses.debugging_stage.blank"))

        answer_field.fill_in(with: "Likely causes:\nA retry or a double click.\n\nWhat to check first, and why:\nThe job log.")
        lock_in

        expect(page).to have_text(stage_two_hint)
        expect(answer_field["data-stage"]).to eq("2")
        expect(answer_field.value).to eq("#{sub_prompts[:middle].join("\n\n\n")}\n")
        expect(page).to have_css(".debugging-stage .answer-display", text: "A retry or a double click.")
      end
    end
  end
end
