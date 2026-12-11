require "rails_helper"

RSpec.describe DebuggingStages do
  let(:response) { DailyResponse.new }
  let(:stage) { { "answer" => "Check whether the job ran twice.", "frozen_at" => "2026-12-10T10:00:00Z" } }

  it "reads no frozen stage from an empty column" do
    expect(response.debugging_stages).to eq({})
    expect(response.frozen_debugging_stages("debugging")).to eq([])
    expect(response.frozen_debugging_stage_count("debugging")).to eq(0)
  end

  it "reads the frozen stages of one section in order" do
    later = stage.merge("answer" => "The retry has no idempotency key.")
    response.debugging_stages = { "debugging" => [ stage, later ] }

    expect(response.frozen_debugging_stages("debugging")).to eq([ stage, later ])
    expect(response.frozen_debugging_stage_count(:debugging)).to eq(2)
  end

  it "stops at the first entry it cannot read, so a later stage never counts without the earlier one" do
    response.debugging_stages = { "debugging" => [ stage, { "answer" => 3 }, stage ] }

    expect(response.frozen_debugging_stages("debugging")).to eq([ stage ])
  end

  it "reads a malformed column as no stages" do
    [ { "debugging" => "text" }, { "debugging" => { "answer" => "x" } }, [] ].each do |value|
      response.debugging_stages = value
      expect(response.frozen_debugging_stages("debugging")).to eq([])
    end
  end

  it "reads no stages when the loaded schema has no column yet" do
    allow(response).to receive(:has_attribute?).and_call_original
    allow(response).to receive(:has_attribute?).with(:debugging_stages).and_return(false)

    expect(response.frozen_debugging_stages("debugging")).to eq([])
  end

  describe "the section a response reads" do
    include AuthHelpers

    let(:user) { create_fake_provider_user }
    let(:exercise) do
      DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails", section_order: %w[debugging],
                            problem_set: { "debugging" => FakeService::Debugging::DUPLICATE_CHARGE.deep_dup.merge("pitched_at" => "mid_level") })
    end
    let(:row) { user.daily_responses.create!(daily_exercise: exercise, date: exercise.date) }

    before { row.freeze_debugging_stage!("debugging", stage: 1, answer: "Check the job log.", shown_scope: exercise.draft_scope) }

    it "keeps section_data the stored section once a stage is frozen, so a comparison with the set still matches" do
      expect(row.reload.section_data("debugging")).to eq(exercise.problem_set["debugging"])
    end

    it "adds the frozen stages only in the reader that answers and grading use" do
      expect(row.reload.section_with_stages("debugging")[ExerciseSection::Debugging::Stages::FROZEN_FIELD].map { |stage| stage["answer"] })
        .to eq([ "Check the job log." ])
      expect(row.answered?("debugging")).to be(true)
      expect(row.answer_for("debugging")).to eq("Stage 1: Check the job log.")
    end
  end
end
