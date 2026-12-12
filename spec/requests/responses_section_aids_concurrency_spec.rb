require "rails_helper"

RSpec.describe "A Duck turn racing a submit on PostgreSQL", type: :request do
  self.use_transactional_tests = false

  let!(:user) { create_fake_provider_user(email: "aids-race-#{SecureRandom.hex(8)}@example.com") }
  let!(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails", section_order: %w[pattern],
      problem_set: { "pattern" => { "concept" => "memoization", "question" => "Explain when to memoize." } })
  end

  before do
    login_as(user)
    append_turn(exercise, 0)
  end

  after { AccountDeletion.call(user) }

  def another_tab
    ActionDispatch::Integration::Session.new(Rails.application).tap do |tab|
      key = Rails.application.config.session_options[:key]
      tab.cookies[key] = cookies[key]
    end
  end

  def in_another_connection(&work)
    CallerZoneThread.start do
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        connection.execute("SET lock_timeout = '10s'")
        work.call(connection)
      ensure
        connection.execute("RESET lock_timeout")
      end
    end
  end

  def wait_for_blocked(thread, pid)
    Timeout.timeout(10) do
      loop do
        blocked = ActiveRecord::Base.uncached do
          ActiveRecord::Base.connection.select_value("SELECT cardinality(pg_blocking_pids(#{Integer(pid)}))")
        end
        break if blocked.positive?
        raise "the racing work finished without waiting for the lock" unless thread.alive?

        Thread.pass
      end
    end
  end

  def start_racing(&work)
    ready = Queue.new
    racing = nil
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
      racing = in_another_connection do |connection|
        ready << connection.select_value("SELECT pg_backend_pid()")
        work.call
      end
      wait_for_blocked(racing, Timeout.timeout(10) { ready.pop })
    end
    racing
  end

  def append_turn(set, version)
    DuckThread.append!(set, "pattern", message: "stuck", answer: "What runs first?",
                       expected_version: version, expected_scope: set.draft_scope)
  end

  def submit_params
    { response: { answers: { pattern: "Memoize a pure, repeated lookup." }, section_ratings: { pattern: "right_level" },
                  draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision, submit: "1" } }
  end

  def stored_turns = DuckThread.find_by!(daily_exercise: exercise).user_turn_count("pattern")
  def recorded_turns = user.daily_responses.find_by!(daily_exercise: exercise).section_aids.dig("sections", "pattern", "duck_turns")

  it "refuses a Duck turn that waited on the submit, so the recorded count matches the stored turns" do
    racing = nil
    allow_any_instance_of(DailyExercise).to receive(:duck_use_by_section).and_wrap_original do |original|
      racing ||= start_racing { append_turn(DailyExercise.find(exercise.id), 1) }
      original.call
    end

    post responses_path, params: submit_params, as: :json

    expect(response).to have_http_status(:ok)
    expect(racing.value).to eq(:submitted)
    expect(stored_turns).to eq(1)
    expect(recorded_turns).to eq(1)
  ensure
    racing&.join
  end

  it "counts a Duck turn the submit waited on" do
    tab, racing = another_tab, nil
    allow_any_instance_of(DuckThread).to receive(:put).and_wrap_original do |original, *args|
      racing ||= start_racing { tab.post responses_path, params: submit_params, as: :json }
      original.call(*args)
    end

    expect(append_turn(exercise.reload, 1)).to eq(2)
    racing.value

    expect(tab.response).to have_http_status(:ok)
    expect(stored_turns).to eq(2)
    expect(recorded_turns).to eq(2)
  ensure
    racing&.join
  end
end
