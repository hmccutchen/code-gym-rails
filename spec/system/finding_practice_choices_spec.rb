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
end
