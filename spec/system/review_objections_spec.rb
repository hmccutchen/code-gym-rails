require "rails_helper"

RSpec.describe "Objecting to an original review claim", type: :system, with_csrf: true do
  include FindingSourceFixtures

  it "keeps the explanation and disputed point together on Today and History" do
    user = create_fake_provider_user
    day = finding_source_response(user)
    explanation = "I explained the name in my answer."
    claim = day.ai_review.dig("code_review", "missed").first
    visit_as(user)
    within("#objections-#{day.id}-code_review") do
      find("summary", text: "Object to a missed point").click
      choose "Point 1 #{claim}"
      fill_in "Why do you disagree?", with: explanation
      click_button "Save objection"
    end
    expect(page).to have_text("Objection saved.")
    visit history_path
    within("#objections-#{day.id}-code_review") do
      expect(page).to have_css("blockquote", text: claim)
      expect(page).to have_text(explanation)
    end
  end
end
