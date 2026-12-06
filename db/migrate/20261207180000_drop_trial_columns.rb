# Reasoning in docs/code-notes/db/migrate/20261207180000_drop_trial_columns.md.
class DropTrialColumns < ActiveRecord::Migration[8.1]
  LOCK_TIMEOUT = "5s"

  def up
    execute("SET LOCAL lock_timeout = '#{LOCK_TIMEOUT}'")
    remove_foreign_key :users, :invite_codes
    remove_index :users, :invite_code_id
    remove_column :users, :invite_code_id, :bigint
    remove_column :users, :trial_started_at, :datetime
    remove_column :users, :trial_ends_at, :datetime
    remove_column :users, :trial_consented_at, :datetime
    drop_table :invite_codes
    remove_index :api_usages, name: "index_api_usages_on_provider_and_house_key_and_created_at"
    remove_column :api_usages, :house_key, :boolean, default: false, null: false
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
