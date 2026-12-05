require "rails_helper"
require Rails.root.join("db/migrate/20261204120000_add_provider_model_routing_schema").to_s

RSpec.describe "Model routing schema changes while a usage write holds the table" do
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }

  def migrate(direction, statement_timeout: "0")
    connection.transaction do
      connection.execute("SET LOCAL statement_timeout = #{connection.quote(statement_timeout)}")
      ActiveRecord::Migration.suppress_messages { AddProviderModelRoutingSchema.new.migrate(direction) }
    end
  end

  def during_usage_write
    locked = Queue.new
    release = Queue.new
    holder = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do |other|
        other.transaction do
          other.execute("LOCK TABLE api_usages IN ROW EXCLUSIVE MODE")
          locked << true
          release.pop
        end
      end
    end

    locked.pop(timeout: 5) || raise("Usage writer did not acquire its table lock")
    yield
  ensure
    release << true
    holder.value
  end

  it "abandons the upgrade before waiting on the writer and leaves the old schema intact" do
    migrate(:down)

    during_usage_write do
      expect { migrate(:up, statement_timeout: "2s") }.to raise_error(ActiveRecord::LockWaitTimeout)
      expect(connection.column_exists?(:users, :ai_model_preferences)).to be(false)
      expect(connection.table_exists?(:provider_model_catalogs)).to be(false)
    end
  ensure
    migrate(:up) unless connection.table_exists?(:provider_model_catalogs)
  end

  it "abandons the downgrade before waiting on the writer and leaves the new schema intact" do
    during_usage_write do
      expect { migrate(:down, statement_timeout: "2s") }.to raise_error(ActiveRecord::LockWaitTimeout)
      expect(connection.column_exists?(:api_usages, :requested_model)).to be(true)
      expect(connection.table_exists?(:provider_model_catalogs)).to be(true)
    end
  end
end
