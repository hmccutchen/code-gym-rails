require "rails_helper"

RSpec.describe "Recording the help used before submitting", type: :system do
  let(:user) { create_fake_provider_user }

  around { |example| travel_to(a_weekday) { example.run } }

  def write_reference(concept)
    ConceptReference.create!(
      user: user, concept: concept, language: "ruby_rails",
      tagline: "A short tagline", explanation: "A short explanation.",
      code_example: "puts :example", senior_lens: "A senior's view."
    )
  end

  def section(key)
    find(%(details.section[data-section-fold="#{key}"]))
  end

  def concept_reference(key)
    section(key).find(%(details.ref[data-section-aid="reference"]))
  end

  def stored_aids
    DailyResponse.find_by(user: user)&.section_aids || {}
  end

  def wait_for_stored_aid(key, aid)
    wait_for { stored_aids.dig("sections", key, aid) == true }
  end

  def submit_and_wait_for_record
    click_button "Submit answers"
    expect(page).to have_content("Review ready!")
    wait_for { stored_aids["recorded"] == true }
  end

  it "keeps a hint opened and closed again, sent with the rating's save" do
    visit_with_existing_set(user, keys: %w[code_review])
    fill_in_answer("code_review", "Move the orders query out of the loop.")

    hint = find(%(.hint-slot[data-hint-for="code_review"] details.hint))
    hint.find("summary").click
    expect(hint[:open]).not_to be_nil
    hint.find("summary").click
    expect(page).to have_css(%(.hint-slot[data-hint-for="code_review"] details.hint:not([open])))

    rate_section("code_review")
    wait_for_stored_aid("code_review", "hint")
    expect(stored_aids["sections"]["code_review"]).not_to have_key("reference")
  end

  it "records a concept reference the learner opened, frozen at submit" do
    write_reference("open_closed")
    visit_with_existing_set(user, keys: %w[design_comparison])

    reference = concept_reference("design_comparison")
    expect(reference[:open]).to be_nil
    reference.find("summary").click
    expect(page).to have_css(%(details.section[data-section-fold="design_comparison"] details.ref[data-section-aid="reference"][open]))

    fill_in_answer("design_comparison", "Piece A keeps the new case out of the existing branches.")
    rate_section("design_comparison")
    submit_and_wait_for_record

    expect(stored_aids).to eq("recorded" => true, "sections" => { "design_comparison" => { "reference" => true } })
  end

  it "skips a reference the page opened until the learner closes and reopens it" do
    write_reference("n_plus_one")
    visit_with_existing_set(user, keys: %w[code_review])

    reference = concept_reference("code_review")
    expect(reference[:open]).not_to be_nil
    # Chromium's own toggle for a details rendered open can land before or after the controller connects.
    reference.execute_script("this.dispatchEvent(new Event('toggle'))")
    fill_in_answer("code_review", "Move the orders query out of the loop.")
    rate_section("code_review")
    wait_for_answers_settled
    expect(stored_aids.dig("sections", "code_review", "reference")).to be_nil

    reference.find("summary").click
    expect(page).to have_css(%(details.section[data-section-fold="code_review"] details.ref[data-section-aid="reference"]:not([open])))
    reference.find("summary").click
    expect(page).to have_css(%(details.section[data-section-fold="code_review"] details.ref[data-section-aid="reference"][open]))
    fill_in_answer("code_review", "Sum the order totals in one grouped query before the loop.")
    wait_for_stored_aid("code_review", "reference")
  end

  it "does not record the architecture section's own reference" do
    visit_with_existing_set(user, keys: %w[architecture])

    own_reference = section("architecture").find("details.ref:not([data-section-aid])")
    own_reference.find("summary").click
    expect(page).to have_css(%(details.section[data-section-fold="architecture"] details.ref:not([data-section-aid])[open]))

    fill_in_answer("architecture", "Charge in the request and send the receipt from a job.")
    rate_section("architecture")
    submit_and_wait_for_record

    expect(stored_aids).to eq("recorded" => true, "sections" => {})
  end
end
