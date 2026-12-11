class AddSectionAidsToDailyResponses < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :daily_responses, :section_aids, :jsonb, default: {}, null: false
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE daily_responses IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM daily_responses WHERE section_aids <> '{}'::jsonb LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain the help each learner used on a section."
    end

    remove_column :daily_responses, :section_aids
  end
end
