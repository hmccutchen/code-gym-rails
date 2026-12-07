require "rails_helper"
require Rails.root.join("db/migrate/20261006150000_create_invite_codes").to_s
require Rails.root.join("db/migrate/20261006150100_add_trial_to_users").to_s
require Rails.root.join("db/migrate/20261207180000_drop_trial_columns").to_s

RSpec.describe DropTrialColumns do
  let(:connection) { ActiveRecord::Base.connection }

  before do
    ActiveRecord::Migration.suppress_messages do
      CreateInviteCodes.new.migrate(:up)
      AddTrialToUsers.new.migrate(:up)
    end
    connection.add_column :api_usages, :house_key, :boolean, default: false, null: false
    connection.add_index :api_usages, %i[provider house_key created_at]
  end

  after { [ User, ApiUsage ].each(&:reset_column_information) }

  def migrate(direction = :up)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end

  it "drops the trial columns, the invite codes table and the house-key column with their index and foreign key" do
    migrate

    expect(connection.table_exists?(:invite_codes)).to be(false)
    expect(connection.foreign_keys(:users).map(&:to_table)).not_to include("invite_codes")
    expect(connection.columns(:users).map(&:name)).not_to include("invite_code_id", "trial_started_at", "trial_ends_at", "trial_consented_at")
    expect(connection.column_exists?(:api_usages, :house_key)).to be(false)
    expect(connection.index_name_exists?(:api_usages, "index_api_usages_on_provider_and_house_key_and_created_at")).to be(false)
  end

  it "keeps every user and usage row" do
    user = User.create!(email: "kept@example.com")
    user.api_usages.create!(purpose: "review_response", date: Date.current, provider: "anthropic", tokens_in: 1, tokens_out: 1)

    expect { migrate }.not_to(change { [ User.count, connection.select_value("SELECT COUNT(*) FROM api_usages") ] })
  end

  it "refuses to roll back, since the release before it ignores these columns and nothing needs them back" do
    migrate

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration)
  end
end

RSpec.describe "Dropping the trial columns while another session holds a table" do
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }

  before do
    ActiveRecord::Migration.suppress_messages do
      CreateInviteCodes.new.migrate(:up)
      AddTrialToUsers.new.migrate(:up)
    end
    connection.add_column :api_usages, :house_key, :boolean, default: false, null: false
    connection.add_index :api_usages, %i[provider house_key created_at]
  end

  after do
    connection.remove_column :api_usages, :house_key if connection.column_exists?(:api_usages, :house_key)
    ActiveRecord::Migration.suppress_messages { AddTrialToUsers.new.migrate(:down) } if connection.column_exists?(:users, :trial_ends_at)
    connection.drop_table :invite_codes if connection.table_exists?(:invite_codes)
    [ User, ApiUsage ].each(&:reset_column_information)
  end

  def hold_usage_lock_for(seconds, locked)
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do |other|
        other.transaction do
          other.execute("LOCK TABLE api_usages IN ACCESS SHARE MODE")
          locked << true
          sleep seconds
        end
      end
    end
  end

  it "gives up after the lock timeout and drops nothing" do
    stub_const("DropTrialColumns::LOCK_TIMEOUT", "200ms")
    locked = Queue.new
    holder = hold_usage_lock_for(3, locked)
    locked.pop

    expect {
      ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
        connection.transaction { ActiveRecord::Migration.suppress_messages { DropTrialColumns.new.migrate(:up) } }
      end
    }.to raise_error(ActiveRecord::LockWaitTimeout)
    expect(connection.column_exists?(:users, :trial_ends_at)).to be(true)
    expect(connection.table_exists?(:invite_codes)).to be(true)
    expect(connection.column_exists?(:api_usages, :house_key)).to be(true)
  ensure
    holder&.join
  end
end
