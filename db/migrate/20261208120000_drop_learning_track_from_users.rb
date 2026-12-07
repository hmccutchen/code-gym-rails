class DropLearningTrackFromUsers < ActiveRecord::Migration[8.1]
  LOCK_TIMEOUT = "5s"

  def up
    execute("SET LOCAL lock_timeout = '#{LOCK_TIMEOUT}'")
    remove_column :users, :learning_track, :string
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
