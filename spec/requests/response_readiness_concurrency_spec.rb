require "rails_helper"

RSpec.describe "Readiness racing a save on PostgreSQL", type: :request do
  self.use_transactional_tests = false

  let!(:user) { create_fake_provider_user }
  let!(:exercise) do
    user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current,
      problem_set: { "code_review" => FakeService::EXERCISE_PROBLEM_SET.fetch("code_review") }, section_order: %w[code_review])
  end
  let!(:draft) do
    exercise.create_daily_response!(user: user, date: exercise.date, answers: { "code_review" => "Before." },
      section_ratings: { "code_review" => "right_level" })
  end

  before { login_as(user) }
  after { AccountDeletion.call(user) }

  def another_tab
    ActionDispatch::Integration::Session.new(Rails.application).tap do |tab|
      key = Rails.application.config.session_options[:key]
      tab.cookies[key] = cookies[key]
    end
  end

  it "returns one locked snapshot and never overwrites the concurrent edit" do
    reading, saving, start = another_tab, another_tab, Queue.new
    payload = { draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision,
      answers: { code_review: "Before." }, section_ratings: { code_review: "right_level" } }
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
      tasks = [
        -> { reading.post readiness_responses_path, params: { response: payload }, as: :json },
        -> { saving.post responses_path, params: { response: payload.merge(answers: { code_review: "" }) }, as: :json }
      ].map do |work|
        CallerZoneThread.start do
          ActiveRecord::Base.connection_pool.with_connection do
            start.pop
            work.call
          end
        end
      end
      tasks.size.times { start << true }
      tasks.each(&:join).each(&:value)
    end

    expect([ reading.response.status, saving.response.status ]).to eq([ 200, 200 ])
    state = reading.response.parsed_body
    if state.fetch("matches_draft")
      expect(state).to include("answered_sections" => [ "code_review" ], "submit_blocker" => nil)
    else
      expect(state).to include("answered_sections" => [], "submit_blocker" => "unanswered")
    end
    expect(draft.reload.answers).to eq("code_review" => "")
    expect(exercise.reload.daily_response.id).to eq(draft.id)
  end
end
