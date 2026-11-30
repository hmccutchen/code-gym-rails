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
end
