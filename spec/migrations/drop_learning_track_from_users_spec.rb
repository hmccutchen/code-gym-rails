require "rails_helper"
require Rails.root.join("db/migrate/20261208120000_drop_learning_track_from_users").to_s

RSpec.describe DropLearningTrackFromUsers, :legacy_learning_track do
  let(:connection) { ActiveRecord::Base.connection }

  after { User.reset_column_information }

  def migrate(direction = :up)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end

  it "drops the column" do
    migrate

    expect(connection.column_exists?(:users, :learning_track)).to be(false)
  end

  it "keeps every user row" do
    User.create!(email: "kept@example.com")

    expect { migrate }.not_to(change { connection.select_value("SELECT COUNT(*) FROM users") })
  end

  it "refuses to roll back, since the release before it ignores the column and nothing needs it back" do
    migrate

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration)
  end
end
