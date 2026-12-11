require "rails_helper"

RSpec.describe "A Guided System Design section on the page", type: :request do
  let(:user) { create_user_with_key }
  let(:section) do
    ProblemSetIngest.call({ "system_design" => FakeService::SystemDesign::GUIDED.deep_dup }, language: "ruby_rails",
      expected_keys: [ "system_design" ], daily: DailyKinds::DEFAULT, pitched_at: { "system_design" => "junior" },
      support_modes: { "system_design" => "guided" }).problem_set.fetch("system_design")
  end
  let(:best) { section.dig("answer_key", "parts", "part_1", "best") }
  let(:best_text) { ExerciseSection::SystemDesign::Parts.read(section).first.sample_text }

  before { login_as(user) }

  def reviewed_set
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "system_design" => section }, section_order: [ "system_design" ],
      plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
    DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
      answers: { "system_design" => StructuredAnswer.encode({ "part_1" => best, "synthesis" => "The server owns the cutoff." }, section) },
      section_ratings: { "system_design" => "right_level" },
      ai_review: { "system_design" => { "rating" => "solid", "correct" => "Clear parts" } })
  end

  it "shows each keyed option after review as the sample design's choice" do
    reviewed_set

    get root_path

    expect(response.body).to include("The sample design chose: #{CGI.escapeHTML(best_text)}")
    expect(response.body).not_to include("Best fit")
  end

  it "shows the learner's chosen option in words and skips a keyed option the step does not hold" do
    section["answer_key"]["parts"]["part_2"]["best"] = "z"
    reviewed_set

    get root_path

    expect(response.body).to include("You chose #{CGI.escapeHTML(best_text)}", "The server owns the cutoff.")
    expect(response.body.scan("The sample design chose:").size).to eq(1)
  end

  it "autosaves a full written answer whose escapes outgrow the stored limit, without calling the page out of date" do
    section["parts"].each { |part| part.delete("options") }
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "system_design" => section }, section_order: [ "system_design" ],
      plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
    limit = ExerciseSection::SystemDesign::Parts::MAX_WRITTEN_LENGTH
    full = section["parts"].to_h { |part| [ part["id"], "\u0001" * (limit - 1) + "x" ] }
    answer = StructuredAnswer.encode(full, section)

    post responses_path, params: { response: { answers: { system_design: answer }, draft_scope: exercise.draft_scope } }, as: :json

    expect(answer.length).to be > UserText::MAX_ANSWER_LENGTH
    expect(response).to have_http_status(:ok)
    saved = StructuredAnswer.decode(exercise.reload.daily_response.answers["system_design"], section)
    expect(saved).to eq(full.transform_values { |given| given.delete("\u0001") })
  end
end

RSpec.describe "Setup's note on System Design support", type: :request do
  it "says Guided work does not count toward the level and when Automatic moves a junior on" do
    login_as(create_user_with_key)

    get setup_path

    note = Nokogiri::HTML(response.body).at_css("#variant-note-system_design").text
    expect(note).to include("doesn't count toward your level",
                            "#{ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT} passing designs in steps in a row")
  end
end
