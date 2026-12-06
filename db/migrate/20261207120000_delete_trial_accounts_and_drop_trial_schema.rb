# Reasoning in docs/code-notes/db/migrate/20261207120000_delete_trial_accounts_and_drop_trial_schema.md.
class DeleteTrialAccountsAndDropTrialSchema < ActiveRecord::Migration[8.1]
  LOCK_TIMEOUT = "5s"

  TRIAL_USERS = <<~SQL.squish.freeze
    SELECT id FROM users
    WHERE api_keys IS NULL
      AND (invite_code_id IS NOT NULL OR trial_started_at IS NOT NULL
           OR trial_ends_at IS NOT NULL OR trial_consented_at IS NOT NULL)
  SQL

  TRIAL_EXERCISES = "SELECT id FROM daily_exercises WHERE user_id IN (#{TRIAL_USERS})".freeze

  TRIAL_RESPONSES = "SELECT id FROM daily_responses WHERE user_id IN (#{TRIAL_USERS}) " \
                    "OR daily_exercise_id IN (#{TRIAL_EXERCISES})".freeze

  OWNED_BY_USER = %w[
    learner_items push_subscriptions api_usages concept_masteries featured_concepts
    level_suggestion_events daily_kind_swaps concept_references recognition_guides
  ].freeze

  def up
    execute "SET LOCAL lock_timeout = '#{LOCK_TIMEOUT}'"
    execute "#{TRIAL_USERS} ORDER BY id FOR UPDATE"
    delete_trial_accounts
    execute "DELETE FROM api_usages WHERE house_key"
    drop_trial_schema
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def delete_trial_accounts
    execute "DELETE FROM review_follow_ups WHERE daily_response_id IN (#{TRIAL_RESPONSES})"
    execute "DELETE FROM judge_solves WHERE user_id IN (#{TRIAL_USERS}) OR daily_exercise_id IN (#{TRIAL_EXERCISES})"
    %w[duck_threads daily_responses learner_notes daily_recalls].each { |table| delete_by_user_or_exercise(table) }
    execute "DELETE FROM exercise_additions WHERE daily_exercise_id IN (#{TRIAL_EXERCISES})"
    execute "DELETE FROM daily_exercises WHERE user_id IN (#{TRIAL_USERS})"
    OWNED_BY_USER.each { |table| execute "DELETE FROM #{table} WHERE user_id IN (#{TRIAL_USERS})" }
    execute "UPDATE suggested_concepts SET reviewed_by_id = NULL WHERE reviewed_by_id IN (#{TRIAL_USERS})"
    execute "DELETE FROM users WHERE id IN (#{TRIAL_USERS})"
  end

  def delete_by_user_or_exercise(table)
    execute "DELETE FROM #{table} WHERE user_id IN (#{TRIAL_USERS}) OR daily_exercise_id IN (#{TRIAL_EXERCISES})"
  end

  def drop_trial_schema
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
end
