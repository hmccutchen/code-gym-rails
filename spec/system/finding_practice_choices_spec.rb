require "rails_helper"

RSpec.describe "Finding practice choices", type: :system, with_csrf: true do
  include FindingSourceFixtures
  let(:user) { create_fake_provider_user }

  it "schedules one recommendation and lets the learner cancel and restore it" do
    finding_source_response(user)
    visit_as(user)
    visit history_path
    within(".finding-choice") { click_button "Practice next session" }
    expect(page).to have_button("Cancel practice")

    visit progress_path
    within(".finding-choice") { click_button "Cancel practice" }
    expect(page).to have_button("Restore to schedule", visible: :all)
    find(".finding-saved > summary").click
    within(".finding-choice") { click_button "Restore to schedule" }
    expect(page).to have_button("Cancel practice")
  end

  it "returns to a completed cued attempt and schedules later practice as a separate choice" do
    day = finding_source_response(user)
    source = FindingSource.for(day, "code_review")
    practice = day.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "available")
    practice.create_finding_practice_attempt!(status: "completed", language: "ruby_rails",
      artifact: { "snippet" => "shipments.each { |s| notify(s.owner) }", "question" => "How many queries are made?" },
      target: { "finding_key" => source.finding_key }, answer: "One query for each owner.",
      result: { "outcome" => "addressed", "feedback" => "You identified the repeated reads.",
        "artifact_quote" => "notify(s.owner)", "answer_quote" => "each owner" })

    visit_as(user)
    visit history_path
    click_link "View practice result"
    expect(page).to have_text("You addressed the finding in this cued attempt")
    expect(page).to have_text("You identified the repeated reads.")
    expect(page).to have_text("One query for each owner.")
    click_button "Practice next session"
    expect(page).to have_current_path(progress_path)
    expect(page).to have_button("Cancel practice")
  end
end
