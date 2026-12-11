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

  describe "freezing a stage" do
    include AuthHelpers

    let(:user) { create_fake_provider_user }
    let(:exercise) do
      DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails", section_order: %w[code_review debugging],
                            problem_set: { "code_review" => FakeService::EXERCISE_PROBLEM_SET["code_review"],
                                           "debugging" => FakeService::Debugging::DUPLICATE_CHARGE.deep_dup.merge("pitched_at" => "mid_level") })
    end
    let(:row) { user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, answers: { "debugging" => "draft" }) }

    def freeze(stage, answer: "Check the job log.", section: "debugging", scope: exercise.draft_scope, on: row)
      on.freeze_debugging_stage!(section, stage: stage, answer: answer, shown_scope: scope)
    end

    def frozen_answers = row.reload.frozen_debugging_stages("debugging").map { |stage| stage["answer"] }

    it "reveals: freezes the answer, clears the draft and describes the stage it froze" do
      outcome = freeze(1)

      expect(outcome.status).to eq(:revealed)
      expect(outcome.frozen_stage).to include("number" => 1, "answer" => "Check the job log.")
      expect(outcome).to have_attributes(open_stage: 2, total: 3, open_draft: "")
      expect(frozen_answers).to eq([ "Check the job log." ])
      expect(row.answers["debugging"]).to eq("")
    end

    it "repeats: the stage just frozen, posted again, describes the stored answer and the open stage's draft and changes nothing" do
      freeze(1)
      row.reload.update!(answers: { "debugging" => "Another tab's stage 2 draft." })
      outcome = freeze(1, answer: "Something else.")

      expect(outcome.status).to eq(:repeated)
      expect(outcome.frozen_stage).to include("number" => 1, "answer" => "Check the job log.")
      expect(outcome).to have_attributes(open_stage: 2, total: 3, open_draft: "Another tab's stage 2 draft.")
      expect(frozen_answers).to eq([ "Check the job log." ])
      expect(row.answers["debugging"]).to eq("Another tab's stage 2 draft.")
    end

    {
      "a page showing another set" => [ :stale, -> { { scope: "other" } } ],
      "a stage that is not the open one" => [ :stage_mismatch, -> { { stage: 2 } } ],
      "a blank answer" => [ :blank, -> { { answer: "  " } } ],
      "a section with one stage" => [ :not_staged, -> { { section: "code_review" } } ],
      "a section not in the set" => [ :not_staged, -> { { section: "pattern" } } ]
    }.each do |name, (status, change)|
      it "refuses #{name} as #{status} and freezes nothing" do
        options = { stage: 1 }.merge(instance_exec(&change))
        outcome = freeze(options.delete(:stage), **options)

        expect(outcome).to eq(described_class::Freeze.refused(status))
        expect(frozen_answers).to eq([])
      end
    end

    it "refuses a response that is gone by the time the lock is taken as stale" do
      stale = row
      DailyResponse.where(id: stale.id).delete_all

      expect(freeze(1, on: stale)).to eq(described_class::Freeze.refused(:stale))
    end

    it "refuses the last stage, which only submitting freezes" do
      freeze(1)
      freeze(2, answer: "The retry charged again.")

      expect(freeze(3, answer: "A fix.")).to eq(described_class::Freeze.refused(:last_stage))
      expect(frozen_answers.size).to eq(2)
    end

    it "refuses once the set is submitted" do
      row.update!(submitted_at: Time.current)

      expect(freeze(1)).to eq(described_class::Freeze.refused(:submitted))
    end

    it "opens the stage after the frozen ones, says which stage a page shows, and marks the response as having frozen a stage" do
      expect(row.open_debugging_stage("debugging")).to eq(1)
      expect(row.debugging_stage_frozen?).to be(false)

      freeze(1)
      row.reload

      expect(row.open_debugging_stage("debugging")).to eq(2)
      expect(row.open_debugging_stage("code_review")).to eq(1)
      expect(row.debugging_stage_frozen?).to be(true)
      expect(row.stage_shown?("debugging", "2")).to be(true)
      expect(row.stage_shown?("debugging", nil)).to be(false)
      expect(row.stage_shown?("code_review", nil)).to be(true)
    end

    it "freezes the open draft on submit, even an empty one, and only for a staged section" do
      freeze(1)
      row.reload.answers = { "debugging" => "", "code_review" => "An N+1." }
      row.freeze_open_stages_on_submit

      expect(row.frozen_debugging_stages("debugging").map { |stage| stage["answer"] }).to eq([ "Check the job log.", "" ])
      expect(row.frozen_debugging_stages("code_review")).to eq([])
      expect(row.answers).to eq("debugging" => "", "code_review" => "An N+1.")
    end
  end
  describe "freezing a Guided stage" do
    include AuthHelpers

    let(:user) { create_fake_provider_user }
    let(:guided) { FakeService::Debugging::GUIDED.deep_dup.merge("pitched_at" => "junior", "support_mode" => "guided") }
    let(:exercise) do
      DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails", section_order: %w[debugging],
                            problem_set: { "debugging" => guided })
    end
    let(:row) { user.daily_responses.create!(daily_exercise: exercise, date: exercise.date) }

    def freeze(stage, answer) = row.freeze_debugging_stage!("debugging", stage: stage, answer: answer, shown_scope: exercise.draft_scope)

    def template = ExerciseSection::Debugging.scaffold_template(row.reload.section_with_stages("debugging"))

    it "refuses the open stage's untouched sub-prompts as blank, at every stage" do
      expect(freeze(1, template)).to eq(described_class::Freeze.refused(:blank))

      expect(freeze(1, "#{template}A retry.").status).to eq(:revealed)
      expect(template).to start_with("What the new evidence rules in or out:")
      expect(freeze(2, template)).to eq(described_class::Freeze.refused(:blank))
      expect(row.reload.frozen_debugging_stage_count("debugging")).to eq(1)
    end
  end
end
