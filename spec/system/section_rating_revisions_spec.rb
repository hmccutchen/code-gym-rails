require "rails_helper"

RSpec.describe "Revising a rating after review", type: :system, with_csrf: true do
  include FindingSourceFixtures

  it "saves from Today and restores the submitted rating from History" do
    user = create_fake_provider_user
    day = finding_source_response(user)
    visit_as(user)
    within("#rating-#{day.id}-code_review") do
      find("summary", text: "Revise your difficulty rating").click
      select "too hard", from: "How difficult did Code review feel?"
      click_button "Save rating"
    end
    expect(page).to have_text("After review: too hard")
    visit history_path
    within("#rating-#{day.id}-code_review") do
      find("summary", text: "Revise your difficulty rating").click
      select "just right", from: "How difficult did Code review feel?"
      click_button "Save rating"
    end
    expect(page).to have_text("After review: just right")
    expect(page.current_path).to eq(history_path)
    expect(day.reload.section_ratings).to eq("code_review" => "right_level")
  end
end
