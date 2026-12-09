require "rails_helper"

RSpec.describe "Choosing a training focus on Setup", type: :system, with_csrf: true do
  let(:user) { create_fake_provider_user }

  def open_focus
    find("#training-focus summary").click
  end

  def save_focus(label)
    within("#training-focus") do
      choose label
      click_button "Save focus"
    end
  end

  it "lets the learner choose, change and clear the theme for future practice" do
    visit_as(user)
    visit setup_path
    open_focus
    expect(page).to have_checked_field("No focus")
    expect(page).to have_text("New daily exercises can use this theme when their topic is open.")
    [ [ "Testing", "testing" ], [ "Reliability", "reliability" ], [ "No focus", nil ] ].each do |label, key|
      save_focus(label)
      expect(page).to have_text("Training focus saved.")
      expect(page).to have_current_path(setup_path)
      expect(URI(page.current_url).fragment).to eq("training-focus")
      expect(user.reload.focus_areas).to eq(Array(key))
      open_focus
      expect(page).to have_checked_field(label)
    end
  end

  it "shows the conflict beside the latest choice when another tab changes the focus" do
    visit_as(user)
    visit setup_path
    open_focus
    user.update!(focus_areas: [ "maintainability" ])
    save_focus("Testing")

    within("#training-focus") do
      expect(page).to have_css("[role=alert]", text: "Your training focus changed in another tab.")
      expect(page).to have_checked_field("Maintainability")
    end
    expect(user.reload.focus_areas).to eq([ "maintainability" ])
  end

  it "keeps an existing custom focus until the learner chooses a replacement" do
    user.update!(focus_areas: [ "cache invalidation", "job <em>queues</em>" ])
    visit_as(user)
    visit setup_path
    open_focus
    within("#training-focus") do
      expect(page).to have_text("cache invalidation")
      expect(page).to have_text("job <em>queues</em>")
      expect(page).to have_no_css("em, input:checked")
      click_button "Save focus"
    end
    expect(user.reload.focus_areas).to eq([ "cache invalidation", "job <em>queues</em>" ])
    save_focus("Performance")
    expect(page).to have_text("Training focus saved.")
    expect(user.reload.focus_areas).to eq([ "performance" ])
  end
end
