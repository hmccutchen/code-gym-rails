require "rails_helper"

RSpec.describe "Daily recall with submitted history", type: :system do
  let(:user) { create_fake_provider_user }
  let(:question) { RecallQuestionBank.find("ruby-array-alias", 1) }

  around { |example| travel_to(a_weekday + 12.hours) { example.run } }

  before do
    earlier = user.daily_exercises.create!(date: Date.yesterday, language: "ruby_rails", generated_at: 1.day.ago,
      section_order: %w[code_review], problem_set: { "code_review" => { "question" => "Explain the change.", "concept" => question.concept } })
    earlier.create_daily_response!(user: user, date: earlier.date, submitted_at: 1.day.ago,
      answers: { "code_review" => "The original collection changes." }, section_ratings: { "code_review" => "right_level" },
      concept_tags: { "code_review" => question.concept })
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current,
      section_order: %w[architecture], problem_set: { "architecture" => {
        "question" => "Choose an internal tool or a vendor product.", "concept" => "build_vs_buy",
        "scenario" => "A small team needs an internal support portal within a month and has limited maintenance capacity.",
        "options" => [ "Build a custom portal with full control and ongoing maintenance", "Buy a vendor product with recurring fees and limited customization" ] } })
  end

  it "records the answer durably and never offers another question on reload" do
    visit_as(user)
    expect(page).to have_text(question.stem)
    expect(page.html).not_to include(question.explanation)
    choice = question.choices.find { |item| question.correct?(item.fetch("id")) }
    click_button choice.fetch("text")
    expect(page).to have_text(question.explanation)
    expect(user.daily_recalls.sole).to have_attributes(status: "answered", result: "correct")
    visit root_path
    wait_for_js
    expect(page).to have_no_css('.daily-recall:not([hidden])')
    expect(user.daily_recalls.count).to eq(1)
  end

  it "dismisses the offer when practice starts without holding the answer save" do
    visit_as(user)
    expect(page).to have_text(question.stem)
    fill_in_answer("architecture", "Choose the vendor product to avoid operating another service.")
    rate_section("architecture")
    expect_ready_to_submit
    wait_for { user.daily_recalls.sole.status == "skipped" }
    expect(page).to have_no_css('.daily-recall:not([hidden])')
    expect(user.daily_responses.find_by(date: Date.current).answers.fetch("architecture")).to include("vendor product")
  end

  it "shows the first recorded outcome when another device answers the offer" do
    visit_as(user)
    expect(page).to have_text(question.stem)
    user.daily_recalls.sole.update!(status: "answered", selected_choice: question.choices.find { |choice| question.correct?(choice.fetch("id")) }.fetch("id"),
      result: "correct", completed_at: Time.current)
    click_button "I'm not sure"
    expect(page).to have_text(question.explanation)
    expect(user.daily_recalls.sole.status).to eq("answered")
  end

  it "fits phone width and keeps all recall controls reachable" do
    page.driver.with_playwright_page { |pw| pw.viewport_size = { width: 375, height: 667 } }
    visit_as(user)
    expect(page).to have_text(question.stem)
    controls = page.evaluate_script(<<~JS)
      [...document.querySelectorAll('.daily-recall button:not([hidden])')].map(button => {
        const bounds = button.getBoundingClientRect();
        return { height: bounds.height, left: bounds.left, right: bounds.right };
      })
    JS
    expect(controls).not_to be_empty
    controls.each do |bounds|
      expect(bounds.fetch("height")).to be >= 44
      expect(bounds.fetch("left")).to be >= 0
      expect(bounds.fetch("right")).to be <= 375
    end
  end
end
