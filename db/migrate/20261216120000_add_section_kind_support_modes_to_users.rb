class AddSectionKindSupportModesToUsers < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :users, :section_kind_support_modes, :jsonb, default: {}, null: false
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE users IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM users WHERE section_kind_support_modes <> '{}'::jsonb LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain each learner's chosen support for a kind."
    end

    remove_column :users, :section_kind_support_modes
  end
end
