class AddTrainingFocusRevisionToUsers < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :users, :training_focus_revision, :bigint, default: 0, null: false
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE users IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM users WHERE training_focus_revision <> 0 LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain training focus revisions after a learner changes a focus."
    end

    remove_column :users, :training_focus_revision
  end
end
