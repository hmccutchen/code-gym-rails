require "rails_helper"
require Rails.root.join("db/migrate/20261208130000_create_finding_practices").to_s
require Rails.root.join("db/migrate/20261208140000_create_finding_practice_attempts").to_s

RSpec.describe CreateFindingPractices do
  include FindingSourceFixtures

  before { ActiveRecord::Migration.suppress_messages { CreateFindingPracticeAttempts.new.migrate(:down) } }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end

  it "can roll back an empty compatibility table and create it again" do
    migrate(:down)
    expect(ActiveRecord::Base.connection.table_exists?(:finding_practices)).to be(false)
    migrate(:up)
    expect(FindingPractice.count).to eq(0)
  end

  it "retains the source and the learner's choice on rollback after a write" do
    response = finding_source_response(User.create!(email: "finding-migration@example.com"))
    source = FindingSource.for(response, "code_review")
    practice = response.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "dismissed")

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /finding_practices/)
    expect(practice.reload.current_source).to eq(source)
  end
end
