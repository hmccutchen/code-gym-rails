require "rails_helper"

RSpec.describe AiModelPreferenceUpdate do
  self.use_transactional_tests = false

  let!(:user) { User.create!(email: "model-preference-race-#{SecureRandom.hex(8)}@example.com") }

  before do
    user.store_api_key("sk-proj-test-key", provider: "openai")
    user.save!
    routes = AiModelPreferences::RESPONSIBILITIES.to_h { |role| [ role.to_s, {} ] }
    ProviderModelCatalog.create!(user: user, provider: "openai", credential_revision: user.provider_credential_revision("openai"),
      entries: %w[first-model second-model].map { |id| { "id" => id, "status" => "compatible", "routes" => routes } },
      last_success_at: Time.current)
  end

  after { AccountDeletion.call(user) }

  def wait_for_blocked_save(connection, thread, waiting_pid)
    owner_pid = connection.select_value("SELECT pg_backend_pid()")
    User.uncached do
      Timeout.timeout(10) do
        until connection.select_value("SELECT #{Integer(owner_pid)} = ANY(pg_blocking_pids(#{Integer(waiting_pid)}))")
          raise "second save finished without waiting for the first transaction" unless thread.alive?

          Thread.pass
        end
      end
    end
  end

  it "rejects a concurrent save using the same baseline after the first save commits" do
    baseline = AiModelPreferences.baseline(user)
    user_id = user.id
    ready = Queue.new
    competing_save = nil

    User.connection_pool.with_connection do |connection|
      User.transaction do
        expect(described_class.call(user_id: user_id, baseline: baseline, default: "openai:first-model")).to eq(:saved)

        competing_save = CallerZoneThread.start do
          User.connection_pool.with_connection do |other_connection|
            other_connection.execute("SET lock_timeout = '10s'")
            ready << other_connection.select_value("SELECT pg_backend_pid()")
            described_class.call(user_id: user_id, baseline: baseline, default: "openai:second-model")
          ensure
            other_connection.execute("RESET lock_timeout")
          end
        end
        wait_for_blocked_save(connection, competing_save, Timeout.timeout(10) { ready.pop })
      end
    end

    expect(competing_save.value).to eq(:stale)
    expect(user.reload.ai_model_preferences).to eq("default" => { "provider" => "openai", "model" => "first-model" })
  ensure
    competing_save&.join
  end
end
