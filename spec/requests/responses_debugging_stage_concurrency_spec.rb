require "rails_helper"

RSpec.describe "Two tabs freezing the same Debugging stage on PostgreSQL", type: :request do
  self.use_transactional_tests = false

  let!(:user) { create_fake_provider_user(email: "stage-race-#{SecureRandom.hex(8)}@example.com") }
  let!(:exercise) do
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails", section_order: %w[debugging],
      problem_set: { "debugging" => FakeService::Debugging::DUPLICATE_CHARGE.deep_dup.merge("pitched_at" => "mid_level") })
  end
  let!(:draft) { user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, answers: { "debugging" => "" }) }

  before { login_as(user) }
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

  def wait_for_blocked_request(thread, pid)
    Timeout.timeout(10) do
      loop do
        blocked = ActiveRecord::Base.uncached do
          ActiveRecord::Base.connection.select_value("SELECT cardinality(pg_blocking_pids(#{Integer(pid)}))")
        end
        break if blocked.positive?
        raise "request finished without waiting for the first freeze" unless thread.alive?

        Thread.pass
      end
    end
  end

  def freeze_params(answer)
    { section: "debugging", stage: 1, draft_scope: exercise.draft_scope, answers: { debugging: answer } }
  end

  it "freezes stage 1 once: the second tab waits on the lock, then gets the same reveal showing the first tab's answer" do
    tab, ready, racing = another_tab, Queue.new, nil
    allow_any_instance_of(DailyResponse).to receive(:freeze_open_stage).and_wrap_original do |original, *args|
      unless racing
        ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
          racing = in_another_connection do |connection|
            ready << connection.select_value("SELECT pg_backend_pid()")
            tab.post debugging_stage_responses_path, params: freeze_params("Second tab's answer."), as: :json
          end
          wait_for_blocked_request(racing, Timeout.timeout(10) { ready.pop })
        end
      end
      original.call(*args)
    end

    post debugging_stage_responses_path, params: freeze_params("First tab's answer."), as: :json
    racing.value

    expect(response).to have_http_status(:ok)
    expect(tab.response).to have_http_status(:ok)
    expect(JSON.parse(tab.response.body)).to eq(JSON.parse(response.body))
    expect(JSON.parse(tab.response.body)["frozen_html"]).to include(CGI.escapeHTML("First tab's answer."))
    expect(JSON.parse(tab.response.body)["frozen_html"]).not_to include("Second tab")
    expect(draft.reload.frozen_debugging_stages("debugging").map { |stage| stage["answer"] }).to eq([ "First tab's answer." ])
  ensure
    racing&.join
  end
end
