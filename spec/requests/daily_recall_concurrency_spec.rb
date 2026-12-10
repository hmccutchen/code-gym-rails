require "rails_helper"

RSpec.describe "Daily recall concurrency", type: :request do
  self.use_transactional_tests = false

  let!(:user) { create_fake_provider_user }
  let!(:exercise) do
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current,
      section_order: %w[architecture], problem_set: { "architecture" => { "concept" => "build_vs_buy", "question" => "Choose a vendor or an internal project.",
        "scenario" => "A small team needs a billing tool.", "options" => [ "Build", "Buy" ] } })
  end

  before do
    old = user.daily_exercises.create!(date: Date.yesterday, language: "ruby_rails", generated_at: 1.day.ago,
      section_order: %w[code_review], problem_set: { "code_review" => { "question" => "What changes?", "concept" => "array_mutation_pitfalls" } })
    old.create_daily_response!(user: user, date: old.date, answers: { "code_review" => "Both names refer to one object." },
      concept_tags: { "code_review" => "array_mutation_pitfalls" }, submitted_at: 1.day.ago)
    login_as(user)
  end

  after { AccountDeletion.call(user) if User.exists?(user.id) }

  def another_tab
    ActionDispatch::Integration::Session.new(Rails.application).tap do |tab|
      key = Rails.application.config.session_options[:key]
      tab.cookies[key] = cookies[key]
    end
  end

  def race(*tasks)
    start = Queue.new
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
      threads = tasks.map do |work|
        CallerZoneThread.start do
          ActiveRecord::Base.connection_pool.with_connection do
            start.pop
            work.call
          end
        end
      end
      tasks.size.times { start << true }
      threads.each(&:join).each(&:value)
    end
  end

  it "returns the same single offer to simultaneous tabs" do
    first, second = another_tab, another_tab
    race(-> { first.post offer_daily_recall_path, params: { draft_scope: exercise.draft_scope }, as: :json },
      -> { second.post offer_daily_recall_path, params: { draft_scope: exercise.draft_scope }, as: :json })
    expect([ first.response.status, second.response.status ]).to eq([ 200, 200 ])
    expect(first.response.parsed_body.fetch("recall")).to eq(second.response.parsed_body.fetch("recall"))
    expect(user.daily_recalls.count).to eq(1)
  end

  it "keeps the first terminal answer when answer and skip race" do
    post offer_daily_recall_path, params: { draft_scope: exercise.draft_scope }, as: :json
    row = user.daily_recalls.sole
    answering, skipping = another_tab, another_tab
    base = { id: row.id, date: row.date.iso8601 }
    race(-> { answering.post daily_recall_path, params: base.merge(status: "answered", choice_id: "sorted"), as: :json },
      -> { skipping.post daily_recall_path, params: base.merge(status: "skipped"), as: :json })
    expect([ answering.response.status, skipping.response.status ]).to eq([ 200, 200 ])
    expect(answering.response.parsed_body.fetch("status")).to eq(row.reload.status)
    expect(skipping.response.parsed_body.fetch("status")).to eq(row.status)
    expect(%w[answered skipped]).to include(row.status)
    expect(row.completed_at).to be_present
    expect(user.daily_recalls.count).to eq(1)
  end

  it "publishes one prepared question and keeps the first completion across tabs" do
    choices = %w[a b c].map { |id| { "id" => id, "text" => "Choice #{id}" } }
    payload = { "schema_version" => 1, "purpose" => "retention", "concept" => "open_closed", "bucket" => "ruby_rails",
      "stem" => "Which choice extends an existing formatter?", "choices" => choices, "correct_choice_id" => "a", "explanation" => "A registry supports extension." }
    row = user.daily_recalls.create!(daily_exercise: exercise, date: exercise.date, source: "dynamic", status: "ready",
      question_id: SecureRandom.uuid, question_version: 1, question_payload: payload, selected_at: Time.current,
      draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision)
    first, second = another_tab, another_tab

    race(*[ first, second ].map { |tab| -> { tab.post offer_daily_recall_path, params: { draft_scope: exercise.draft_scope }, as: :json } })
    expect([ first.response.status, second.response.status ]).to eq([ 200, 200 ])
    expect(first.response.parsed_body.fetch("recall").dig("question", "id")).to eq(row.question_id)
    expect(second.response.parsed_body).to eq(first.response.parsed_body)
    expect(row.reload).to have_attributes(status: "offered", exposed_at: be_present)

    completion = { id: row.id, date: row.date.iso8601 }
    race(-> { first.post daily_recall_path, params: completion.merge(status: "answered", choice_id: "a"), as: :json },
      -> { second.post daily_recall_path, params: completion.merge(status: "skipped"), as: :json })
    expect([ first.response.status, second.response.status ]).to eq([ 200, 200 ])
    expect(%w[answered skipped]).to include(row.reload.status)
    expect([ first, second ].map { |tab| tab.response.parsed_body.fetch("status") }).to eq([ row.status, row.status ])
    expect(user.daily_recalls.sole).to eq(row)
  end

  describe "an offer beside the job preparing a question" do
    before do
      user.concept_masteries.create!(concept: "array_mutation_pitfalls", language: "ruby_rails", mastered_at: 7.days.ago,
        next_retention_check_on: Date.current, retention_interval_days: 7)
    end

    let(:service) { AiService.for(user) }
    let(:calls) { Queue.new }
    let(:release) { Queue.new }

    def provider(blocking:)
      DailyRecallPreparation::Provider.new(
        generate: lambda do |*args, **options|
          calls << :generate
          release.pop if blocking
          service.generate_recall_question(*args, **options)
        end,
        judge: ->(*args, **options) { service.judge_recall_question(*args, **options) }
      )
    end

    def prepare(blocking: false)
      DailyRecallPreparation.call(user_id: user.id, exercise_id: exercise.id, provider: provider(blocking: blocking))
    end

    def offer(tab = self)
      tab.post offer_daily_recall_path, params: { draft_scope: exercise.draft_scope }, as: :json
    end

    it "omits the card while the job holds the reservation, then stores the question ready" do
      job = CallerZoneThread.start { ActiveRecord::Base.connection_pool.with_connection { prepare(blocking: true) } }
      begin
        ActiveSupport::Dependencies.interlock.permit_concurrent_loads { expect(calls.pop(timeout: 10)).to eq(:generate) }
        tab = another_tab
        offer(tab)
        expect(tab.response.status).to eq(200)
        expect(tab.response.parsed_body).to eq("status" => "omitted")
      ensure
        release << true
        outcome = ActiveSupport::Dependencies.interlock.permit_concurrent_loads { job.value }
      end

      expect(outcome).to eq(:ready)
      expect(user.daily_recalls.sole).to have_attributes(source: "dynamic", status: "ready")
    end

    it "makes no call once the offer has recorded a static question" do
      offer
      expect(response.parsed_body.dig("recall", "id")).to be_present

      expect(prepare).to eq(:skipped)
      expect(calls).to be_empty
      expect(user.daily_recalls.sole).to have_attributes(source: "static", status: "offered")
    end
  end
end
