require "rails_helper"

# The Guided steps for files and PR Review are dormant, so each example ingests its set in Guided mode directly.
RSpec.describe "Answering a Guided multi-file or PR Review section", type: :system do
  def create_set(user, raw, **options)
    result = ProblemSetIngest.call({ "code_review" => raw.deep_dup }, language: "ruby_rails", expected_keys: [ "code_review" ],
      daily: DailyKinds::DEFAULT, pitched_at: { "code_review" => "mid_level" }, code_review_files: 2..2,
      support_modes: { "code_review" => "guided" }, **options)
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails", problem_set: result.problem_set,
      section_order: [ "code_review" ], plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
  end

  def expect_reveal_after_step_one(section, answer:)
    first, consequence, = ExerciseSection::GuidedSteps.read(section)
    option = consequence.options.first["text"]

    expect(page).to have_no_text(option)
    expect(page).to have_text(section["parts"].last["prompt"])
    expect(page).to have_text("The next steps appear once you answer this one.")

    fill_in("Step 1: #{first.prompt}", with: answer)
    expect(page).to have_text(option)
    expect(page).to have_no_text("The next steps appear once you answer this one.")
  end

  it "holds a multi-file section's steps 2 and 3 until step 1 has an answer, below the files" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      section = create_set(user, FakeService::GUIDED_MULTI_FILE_CODE_REVIEW).problem_set.fetch("code_review")
      visit_as(user)
      wait_for_js

      expect(page).to have_text("app/jobs/loyalty_report_job.rb")
      expect_reveal_after_step_one(section, answer: "The sum inside the job's loop.")
    end
  end

  it "holds a PR Review's steps 2 and 3 until step 1 has an answer, with instructions that fit the steps" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      raw = FakeService::PrReview.section("flawed", guided: true)
      section = create_set(user, raw, code_review_mode: :pr_review, pr_review_target: "flawed").problem_set.fetch("code_review")
      visit_as(user)
      wait_for_js

      expect(page).to have_text(I18n.t("sections.pr_review.guided_instructions"))
      expect(page).to have_no_text(I18n.t("sections.pr_review.instructions"))
      expect(page).to have_text(raw["requirements"].first)
      expect_reveal_after_step_one(section, answer: "The caller's branch.")
      expect(page).to have_text(ExerciseSection::CodeReview::PrReview::Guided::FIXED_OPTIONS.fetch("consequence"))
    end
  end
end
