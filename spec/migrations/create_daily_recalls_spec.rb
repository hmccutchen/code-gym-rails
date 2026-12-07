require "rails_helper"
require Rails.root.join("db/migrate/20261130120000_create_daily_recalls").to_s

RSpec.describe CreateDailyRecalls do
  let(:connection) { ActiveRecord::Base.connection }
  let(:user) { User.create!(email: "recall-migration@example.com") }
  let(:exercise) { user.daily_exercises.create!(date: Date.current, language: "ruby_rails", generated_at: Time.current, problem_set: { "architecture" => { "question" => "Explain the choice." } }) }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end

  def table_schema
    {
      columns: connection.columns(:daily_recalls).map { |column| [ column.name, column.sql_type, column.null, column.default ] },
      indexes: connection.indexes(:daily_recalls).map { |index| [ index.name, index.columns, index.unique ] }.sort_by(&:first),
      foreign_keys: connection.foreign_keys(:daily_recalls).map { |key| [ key.column, key.to_table ] }.sort,
      checks: connection.check_constraints(:daily_recalls).map { |check| [ check.name, check.expression ] }.sort
    }
  end

  %w[offered answered uncertain skipped invalidated].each do |status|
    it "refuses rollback with #{status} recall, preserving the row and schema" do
      recall = DailyRecall.create!(user: user, daily_exercise: exercise, date: Date.current,
        question_id: "example", question_version: 1, status: status,
        selected_choice: status == "answered" ? "a" : nil,
        result: status == "answered" ? "correct" : nil,
        completed_at: status == "offered" ? nil : Time.current,
        draft_scope: exercise.draft_scope, manifest_revision: 1,
        selected_at: Time.current, exposed_at: Time.current)
      attributes = recall.attributes
      schema = table_schema

      expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration, /daily_recalls/)

      expect(recall.reload.attributes).to eq(attributes)
      expect(table_schema).to eq(schema)
    end
  end

  it "rolls back an empty table and reapplies the same schema" do
    migrate(:down)
    migrate(:up)
    schema = table_schema

    migrate(:down)

    expect(connection.table_exists?(:daily_recalls)).to be(false)

    migrate(:up)

    expect(table_schema).to eq(schema)
    expect(connection.select_value("SELECT COUNT(*) FROM daily_recalls")).to eq(0)
  end
end
