require "rails_helper"

RSpec.describe "A Guided Code Review section on the page", type: :request do
  let(:user) { create_user_with_key }
  let(:raw) { FakeService::CodeReview::GUIDED }
  let(:section) do
    ProblemSetIngest.call({ "code_review" => raw.deep_dup }, language: "ruby_rails", expected_keys: [ "code_review" ], daily: DailyKinds::DEFAULT,
      pitched_at: { "code_review" => "junior" }, support_modes: { "code_review" => "guided" }).problem_set.fetch("code_review")
  end

  before { login_as(user) }

  def todays_exercise
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "code_review" => section }, section_order: [ "code_review" ],
      plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
  end

  def rendered_step(id)
    Nokogiri::HTML(response.body).at_css(".design-step:has([data-part='#{id}'])")
  end

  it "renders steps 2 and 3 hidden until step 1 has a saved answer, and names step 1 as the lead" do
    exercise = todays_exercise

    get root_path
    expect(Nokogiri::HTML(response.body).at_css("[data-controller='guided-steps']")["data-guided-steps-lead-value"]).to eq("part_1")
    expect(%w[part_1 part_2 part_3 synthesis].map { |id| rendered_step(id).key?("hidden") }).to eq([ false, true, true, false ])

    user.daily_responses.create!(daily_exercise: exercise, date: exercise.date,
                                 answers: { "code_review" => StructuredAnswer.encode({ "part_1" => "The sum call." }, section) })
    get root_path
    expect(%w[part_1 part_2 part_3 synthesis].map { |id| rendered_step(id).key?("hidden") }).to eq([ false, false, false, false ])
  end

  it "shows the snippet and each step before submission, never the planted key or a step's reason" do
    todays_exercise

    get root_path

    expect(response.body).to include(*raw["parts"].map { |part| CGI.escapeHTML(part["prompt"]) }, 'data-guided-steps-target="written"',
                                     'data-guided-steps-target="choice"', "loyalty_tier")
    hidden = [ *raw["answer_key"].values, *raw["parts"].filter_map { |part| part["why"] } ]
    expect(response.body).not_to include(*hidden.map { |text| CGI.escapeHTML(text) })
  end

  describe "after review" do
    let(:pr_section) do
      ProblemSetIngest.call({ "code_review" => FakeService::PrReview.section("flawed", guided: true) }, language: "ruby_rails",
        expected_keys: [ "code_review" ], daily: DailyKinds::DEFAULT, code_review_mode: :pr_review, code_review_files: 2..2,
        pitched_at: { "code_review" => "mid_level" }, pr_review_target: "flawed", support_modes: { "code_review" => "guided" })
        .problem_set.fetch("code_review")
    end

    def reviewed(stored, review)
      exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
        problem_set: { "code_review" => stored }, section_order: [ "code_review" ],
        plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
      answer = StructuredAnswer.encode({ "part_1" => "The caller's branch.", "synthesis" => "Request changes." }, stored)
      DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
        answers: { "code_review" => answer }, section_ratings: { "code_review" => "right_level" }, ai_review: { "code_review" => review })
    end

    def whys(stored) = stored.dig("answer_key", "parts").values.map { |entry| CGI.escapeHTML(entry["why"]) }

    it "shows a Guided PR Review's sample choices and their reasons when the review carries a grade" do
      reviewed(pr_section, ExerciseSection::CodeReview::PrReview::Grading.skipped.merge("rating" => "developing"))

      get root_path

      expect(response.body.scan("The sample answer chose:").size).to eq(2)
      expect(response.body).to include(*whys(pr_section))
    end

    it "hides a Guided PR Review's sample choices and their reasons when the grade was withheld" do
      reviewed(pr_section, ExerciseSection::CodeReview::PrReview::Grading.unavailable)

      get root_path

      expect(response.body).to include("The caller&#39;s branch.", "An overall rating was withheld.")
      expect(response.body).not_to include("The sample answer chose", *whys(pr_section))
    end

    it "still shows a Guided single-file Code Review's sample choices whatever its review holds" do
      reviewed(section, { "correct" => "Clear steps" })

      get root_path

      expect(response.body.scan("The sample answer chose:").size).to eq(2)
      expect(response.body).to include(*whys(section))
    end
  end

  describe "on an automatic day" do
    let(:user) { create_fake_provider_user(daily_section_count: 2) }

    before do
      pin_code_review_mode(:application_code)
      allow(WeightedRoll).to receive(:pick).with(DailyKinds::DEFAULT.index_with { KindPreferences::DEFAULT_MULTIPLIER })
        .and_return(ExerciseSection::CodeReview)
    end

    def generated_section
      GenerateDailyExercisesJob.perform_now(user_id: user.id)
      user.daily_exercises.sole.problem_set.fetch("code_review")
    end

    it "gives a junior a Guided PR Review with PR Review's steps when the roll lands it" do
      allow(WeightedRoll).to receive(:pick).with(ExerciseSection::CodeReview::PrReview::SELECTION_WEIGHTS).and_return("flawed")

      stored = generated_section
      get root_path

      expect(stored).to include("support_mode" => "guided", "review_variant" => "pr_review", "file_2_path" => be_present)
      expect(ExerciseSection::GuidedSteps.read(stored).map(&:id)).to eq(%w[part_1 part_2 part_3 synthesis])
      expect(response.body).to include(CGI.escapeHTML(stored["parts"].first["prompt"]))
    end

    it "gives a standing Guided choice above junior Guided multi-file steps when the roll lands files" do
      user.update!(skill_level: "mid_level", section_kind_support_modes: { "code_review" => "guided" })
      allow(WeightedRoll).to receive(:pick).with(DailyPlan::CODE_REVIEW_FILE_WEIGHTS).and_return(:multi)

      stored = generated_section
      get root_path

      expect(stored).to include("support_mode" => "guided", "file_2_path" => be_present)
      expect(stored).not_to include("review_variant")
      expect(ExerciseSection::GuidedSteps.read(stored).map(&:id)).to eq(%w[part_1 part_2 part_3 synthesis])
      expect(response.body).to include(CGI.escapeHTML(stored["parts"].first["prompt"]))
    end
  end
end
