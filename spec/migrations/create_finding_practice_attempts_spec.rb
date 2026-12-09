require "rails_helper"
require Rails.root.join("db/migrate/20261208140000_create_finding_practice_attempts").to_s

RSpec.describe CreateFindingPracticeAttempts do
  include FindingSourceFixtures

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end

  it "rolls back an empty table and restores the unique finding index and deletion cascade" do
    migrate(:down)
    connection = ActiveRecord::Base.connection
    expect(connection.table_exists?(:finding_practice_attempts)).to be(false)
    migrate(:up)
    expect(connection.index_exists?(:finding_practice_attempts, :finding_practice_id, unique: true)).to be(true)
    foreign_key = connection.foreign_keys(:finding_practice_attempts).sole
    expect([ foreign_key.to_table, foreign_key.on_delete ]).to eq([ "finding_practices", :cascade ])
  end

  it "refuses rollback once a learner has started an attempt" do
    response = finding_source_response(User.create!(email: "attempt-migration@example.com"))
    source = FindingSource.for(response, "code_review")
    practice = response.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "available")
    attempt = practice.create_finding_practice_attempt!(status: "generating", language: "ruby_rails", claimed_at: Time.current)

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /finding_practice_attempts/)
    expect(attempt.reload.finding_practice_id).to eq(practice.id)
  end
end
