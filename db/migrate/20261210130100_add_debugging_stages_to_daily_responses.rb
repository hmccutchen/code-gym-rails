class AddDebuggingStagesToDailyResponses < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :daily_responses, :debugging_stages, :jsonb, default: {}, null: false
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE daily_responses IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM daily_responses WHERE debugging_stages <> '{}'::jsonb LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain each learner's frozen Debugging stage answers."
    end

    remove_column :daily_responses, :debugging_stages
  end
end
