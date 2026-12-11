require "rails_helper"

RSpec.describe "The answer a Guided System Design response hands each post-review prompt" do
  let(:user) do
    User.create!(email: "guided-prompts@example.com", time_zone: "UTC", provider: "fake", api_keys: { "fake" => "fake-key" },
                 learner_notes_enabled: true)
  end
  let(:section) do
    ProblemSetIngest.call({ "system_design" => FakeService::SystemDesign::GUIDED.deep_dup }, language: "ruby_rails",
      expected_keys: [ "system_design" ], daily: DailyKinds::DEFAULT, pitched_at: { "system_design" => "junior" },
      support_modes: { "system_design" => "guided" }).problem_set.fetch("system_design")
  end
  let(:chosen) { section["parts"].first["options"].first }
  let(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails",
      problem_set: { "system_design" => section.merge("concept" => "responsibility_assignment") }, section_order: [ "system_design" ],
      plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
  end
  let!(:response) do
    DailyResponse.create!(user: user, daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
      answers: { "system_design" => StructuredAnswer.encode({ "part_1" => chosen["id"], "synthesis" => "The server owns the cutoff." }, section) },
      section_ratings: { "system_design" => "right_level" },
      ai_review: { "system_design" => { "rating" => "solid", "correct" => "Clear parts", "missed" => [ "The phone list" ] } })
  end
  let(:service) { AiService.for(user) }

  def expect_readable(answer)
    expect(answer).to include(section["parts"].first["prompt"], chosen["text"], "The server owns the cutoff.")
    expect(answer).not_to include("parts:{", section.dig("answer_key", "parts", "part_1", "why"))
  end

  it "gives the explanation prompt the steps and the chosen option in words" do
    allow(ExplainDifferentlyPrompt).to receive(:generate).and_call_original

    service.explain_differently(user, exercise, response, section: "system_design")

    expect(ExplainDifferentlyPrompt).to have_received(:generate) { |answer:, **| expect_readable(answer) }
  end

  it "gives the follow-up prompt the steps and the chosen option in words" do
    allow(FollowUpPrompt).to receive(:generate).and_call_original

    service.answer_follow_up(user, exercise, response, section: "system_design", question: "Why the server?")

    expect(FollowUpPrompt).to have_received(:generate) { |answer:, **| expect_readable(answer) }
  end

  it "gives learner item extraction the steps and the chosen option in words" do
    stub_env("LEARNER_NOTES" => "1")
    allow(LearnerItemsPrompt).to receive(:generate).and_call_original
    LearnerNote.create!(user: user, daily_exercise: exercise, explain_section: "system_design",
      explain_concept: "responsibility_assignment", explain_phrasing: "explain.first", explanation: "Each part owns one thing.")

    ExtractLearnerItemsJob.perform_now(user_id: user.id, daily_exercise_id: exercise.id, daily_response_id: response.id, run: "fallback")

    expect(LearnerItemsPrompt).to have_received(:generate) { |sections:, **| expect_readable(sections.sole[:answer]) }
  end

  it "leaves every other kind's answer as answer_for gives it" do
    expect(ExerciseSection::CodeReview.answer_in_words("It queries per row.", {})).to eq("It queries per row.")
    expect(ExerciseSection::SystemDesign.answer_in_words("A job per event.", { "support_mode" => "independent" })).to eq("A job per event.")
  end
end
