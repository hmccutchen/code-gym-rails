require "rails_helper"

# Steps 2 and 3 appear through the Stimulus controller once step 1 has text, which only a real browser runs.
RSpec.describe "Answering a Guided Code Review section", type: :system do
  def create_guided_set(user)
    result = ProblemSetIngest.call({ "code_review" => FakeService::CodeReview::GUIDED.deep_dup }, language: "ruby_rails",
      expected_keys: [ "code_review" ], daily: DailyKinds::DEFAULT, pitched_at: { "code_review" => "junior" },
      support_modes: { "code_review" => "guided" })
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails", problem_set: result.problem_set,
      section_order: [ "code_review" ], plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
  end

  it "shows steps 2 and 3 once step 1 has an answer, hides them again when it is cleared, and keeps them after a reload" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      section = create_guided_set(user).problem_set.fetch("code_review")
      first, consequence, = ExerciseSection::GuidedSteps.read(section)
      option = consequence.options.first["text"]
      synthesis = section["parts"].last["prompt"]
      visit_as(user)
      wait_for_js

      expect(page).to have_no_text(option)
      expect(page).to have_no_text(consequence.prompt)
      expect(page).to have_text(synthesis)
      expect(page).to have_text("The next steps appear once you answer this one.")

      fill_in("Step 1: #{first.prompt}", with: "The sum inside the loop.")
      expect(page).to have_text(option)
      expect(page).to have_no_text("The next steps appear once you answer this one.")

      fill_in("Step 1: #{first.prompt}", with: "  ")
      expect(page).to have_no_text(option)

      fill_in("Step 1: #{first.prompt}", with: "The sum inside the loop.")
      choose(option)
      wait_for { user.daily_responses.reload.first&.answers&.dig("code_review").to_s.include?("part_2") }

      visit root_path
      wait_for_js
      expect(find_field(option)).to be_checked
      expect(page).to have_no_text("The next steps appear once you answer this one.")
    end
  end
end
