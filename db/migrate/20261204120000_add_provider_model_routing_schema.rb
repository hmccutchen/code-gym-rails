class AddProviderModelRoutingSchema < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE users, api_usages IN ACCESS EXCLUSIVE MODE NOWAIT"
    change_table :users, bulk: true do |t|
      t.jsonb :ai_model_preferences
      t.jsonb :provider_credential_revisions
      t.jsonb :generation_failure_route
    end
    add_column :api_usages, :requested_model, :string

    create_table :provider_model_catalogs do |t|
      t.references :user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :provider, null: false
      t.uuid :credential_revision, null: false
      t.jsonb :entries
      t.datetime :last_success_at
      t.datetime :last_attempt_at
      t.uuid :refresh_claim
      t.string :refresh_status
      t.timestamps
      t.index [ :user_id, :provider ], unique: true
    end
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE users, api_usages, provider_model_catalogs IN ACCESS EXCLUSIVE MODE NOWAIT"
    if routing_data_present?
      raise ActiveRecord::IrreversibleMigration, "Model routing data exists. Keep the additive routing schema."
    end

    drop_table :provider_model_catalogs
    remove_column :api_usages, :requested_model
    remove_columns :users, :ai_model_preferences, :provider_credential_revisions, :generation_failure_route
  end

  private

  def routing_data_present?
    select_value(<<~SQL)
      SELECT EXISTS (
        SELECT 1 FROM users
        WHERE ai_model_preferences IS NOT NULL
           OR provider_credential_revisions IS NOT NULL
           OR generation_failure_route IS NOT NULL
      )
      OR EXISTS (SELECT 1 FROM api_usages WHERE requested_model IS NOT NULL)
      OR EXISTS (SELECT 1 FROM provider_model_catalogs)
    SQL
  end
end
