require "rails_helper"

RSpec.describe DailyRecallPreparation, type: :model do
  include FindingSourceFixtures

  let(:user) { create_fake_provider_user }
  let!(:practice) { scheduled_finding }
  let!(:exercise) do
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current, section_order: [ "architecture" ],
      problem_set: { "architecture" => { "concept" => "build_vs_buy", "title" => "Pick a search tool", "question" => "Which option fits?",
                                         "answer_key" => "SENTINEL-KEY" } })
  end
  let(:calls) { [] }
  let(:verdicts) { [] }

  around { |example| Time.use_zone("UTC") { travel_to(Time.zone.local(2026, 12, 10, 9)) { example.run } } }

  def scheduled_finding
    response = finding_source_response(user, date: Date.yesterday)
    response.update!(submitted_at: Date.yesterday.in_time_zone.noon)
    source = FindingSource.for(response, "code_review")
    response.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "scheduled", scheduled_at: Time.current)
  end

  def provider(during_call: nil, verdict: nil)
    service = AiService.for(user)
    DailyRecallPreparation::Provider.new(
      generate: lambda do |*args, **options|
        calls << [ :generate, options ]
        during_call&.call
        service.generate_recall_question(*args, **options)
      end,
      judge: lambda do |*args, **options|
        calls << [ :judge, options ]
        result = service.judge_recall_question(*args, **options)
        verdict ? verdict.call(result) : result
      end
    )
  end

  def prepare(**options)
    described_class.call(user_id: user.id, exercise_id: exercise.id, provider: provider(**options))
  end

  it "reserves today's row, writes the question with no lock held and stores it ready for the offer" do
    expect(prepare).to eq(:ready)

    recall = user.daily_recalls.sole
    expect(recall).to have_attributes(source: "dynamic", status: "ready", date: Date.current, daily_exercise_id: exercise.id,
      draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision, exposed_at: nil)
    expect(recall.question).to have_attributes(concept: "n_plus_one", bucket: "ruby_rails", purpose: "reinforcement")
    expect(calls.map(&:first)).to eq(%i[generate judge])
    expect(calls.first.last.fetch(:objective).finding_key).to eq(practice.finding_key)
    expect(calls.to_s).not_to include("SENTINEL")
  end

  it "makes one question per local date and none for an exercise that is not today's" do
    prepare
    expect { expect(prepare).to eq(:skipped) }.not_to change(DailyRecall, :count)

    user.daily_recalls.delete_all
    exercise.update_columns(date: Date.current - 3)
    expect(prepare).to eq(:skipped)
    expect(calls.size).to eq(2)
  end

  it "makes no row and no call once the learner has started practice" do
    exercise.create_daily_response!(user: user, date: exercise.date, answers: { "architecture" => "Buy a hosted search tool." })

    expect(prepare).to eq(:skipped)
    expect(user.daily_recalls).to be_empty
    expect(calls).to be_empty
  end

  it "makes no row and no call when no objective fits beside today's exercise" do
    exercise.update!(problem_set: { "architecture" => exercise.problem_set["architecture"].merge("concept" => "n_plus_one") })

    expect(prepare).to eq(:skipped)
    expect(user.daily_recalls).to be_empty
    expect(calls).to be_empty
  end

  it "retries once after a rejected blind check, then deletes the reservation so static recall can still be picked" do
    expect(prepare(verdict: ->(_) { RecallJudgment.parse("choice_id" => "a", "ambiguous" => true, "hints_at_exercise" => false) }))
      .to eq(:released)

    expect(calls.map(&:first)).to eq(%i[generate judge generate judge])
    expect(user.daily_recalls).to be_empty
  end

  it "accepts the retry when only the first blind check rejects" do
    rejected = RecallJudgment.parse("choice_id" => "a", "ambiguous" => false, "hints_at_exercise" => true)
    answers = [ rejected ]
    expect(prepare(verdict: ->(result) { answers.shift || result })).to eq(:ready)
    expect(calls.size).to eq(4)
  end

  it "deletes the reservation after a provider error" do
    stub_const("FakeService::REPLIES", FakeService::REPLIES.merge("generate_recall_question" => "not json"))

    expect(prepare).to eq(:released)
    expect(user.daily_recalls).to be_empty
  end

  {
    ProviderError::TimeoutError => ProviderError::TimeoutError.new("slow"),
    SetupError => SetupError.new("no key")
  }.each do |error_class, error|
    it "deletes the reservation and returns released after a #{error_class}" do
      expect(prepare(during_call: -> { raise error })).to eq(:released)
      expect(user.daily_recalls).to be_empty
    end
  end

  {
    RuntimeError => RuntimeError.new("boom"),
    ActiveRecord::StatementInvalid => ActiveRecord::StatementInvalid.new("lost connection")
  }.each do |error_class, error|
    it "deletes the reservation and re-raises after a #{error_class}" do
      expect { prepare(during_call: -> { raise error }) }.to raise_error(error_class)
      expect(user.daily_recalls).to be_empty
    end
  end

  it "deletes the reservation when the set changes during the call" do
    expect(prepare(during_call: -> { exercise.update!(plan_notes: { "draft_revision" => 1 }) })).to eq(:released)
    expect(user.daily_recalls).to be_empty
  end

  it "deletes the reservation when the learner objects to the finding during the call" do
    expect(prepare(during_call: -> { contest_missed_claim(practice.source_response) })).to eq(:released)
    expect(user.daily_recalls).to be_empty
  end

  it "leaves a row it no longer holds the claim on to whoever holds it" do
    result = prepare(during_call: -> { user.daily_recalls.sole.update_columns(selected_at: 1.minute.from_now) })

    expect(result).to eq(:superseded)
    expect(user.daily_recalls.sole.status).to eq("running")
  end

  it "derives how long a reservation may run from the worst case of its calls" do
    calls = DailyRecall::PREPARATION_ATTEMPTS * (CallProfiles.worst_case_seconds_for("generate_recall_question") +
                                                 CallProfiles.worst_case_seconds_for("judge_recall_question"))

    expect(DailyRecall::PREPARATION_BUDGET).to eq(calls.seconds)
    expect(DailyRecall::PREPARATION_STALE_AFTER).to eq(DailyRecall::PREPARATION_BUDGET + DailyExercise::WRITE_MARGIN)
    expect(PrepareDailyRecallJob.concurrency_duration).to eq(DailyRecall::PREPARATION_BUDGET)
  end

  it "writes nothing when the offer swept its reservation as abandoned during the call" do
    swept = lambda do
      user.daily_recalls.sole.update_columns(selected_at: DailyRecall::PREPARATION_STALE_AFTER.ago - 1.second)
      DailyRecallSession.offer(user: user, draft_scope: exercise.draft_scope)
    end

    expect(prepare(during_call: swept)).to eq(:superseded)
    expect(user.daily_recalls.where(source: "dynamic")).to be_empty
  end

  it "keeps the offer path omitting the card while the question is being written, then offers it once ready" do
    offers = []
    prepare(during_call: -> { offers << DailyRecallSession.offer(user: user, draft_scope: exercise.draft_scope).status })

    expect(offers).to eq([ :omitted ])
    result = DailyRecallSession.offer(user: user, draft_scope: exercise.draft_scope)
    expect(result.status).to eq(:offered)
    expect(result.payload.to_json).not_to include("correct_choice_id", "explanation")
  end
end
