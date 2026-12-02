class AddGeneratedQuestionsToDailyRecalls < ActiveRecord::Migration[8.1]
  LEGACY_STATUS = "status IN ('offered', 'answered', 'uncertain', 'skipped', 'invalidated')".freeze
  GENERATED_SHAPE = <<~SQL.freeze
    CASE status
    WHEN 'pending' THEN selected_at IS NULL AND exposed_at IS NULL AND completed_at IS NULL AND question_payload IS NULL
    WHEN 'running' THEN exposed_at IS NULL AND completed_at IS NULL AND question_payload IS NULL
    WHEN 'ready' THEN selected_at IS NOT NULL AND exposed_at IS NULL AND completed_at IS NULL AND jsonb_typeof(question_payload) = 'object'
    WHEN 'unavailable' THEN exposed_at IS NULL AND completed_at IS NOT NULL AND
      (question_payload IS NULL OR (selected_at IS NOT NULL AND jsonb_typeof(question_payload) = 'object'))
    ELSE (#{LEGACY_STATUS}) AND selected_at IS NOT NULL AND exposed_at IS NOT NULL AND
      jsonb_typeof(question_payload) = 'object' AND ((status = 'offered') = (completed_at IS NULL))
    END
  SQL
  private_constant :LEGACY_STATUS, :GENERATED_SHAPE

  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :daily_recalls, :source, :string, default: "static", null: false
    add_column :daily_recalls, :question_payload, :jsonb
    change_column_null :daily_recalls, :selected_at, true
    change_column_null :daily_recalls, :exposed_at, true
    remove_check_constraint :daily_recalls, name: "daily_recalls_status"
    add_check_constraint :daily_recalls, <<~SQL, name: "daily_recalls_record_shape"
      (CASE source
      WHEN 'static' THEN (#{LEGACY_STATUS}) AND selected_at IS NOT NULL AND exposed_at IS NOT NULL AND question_payload IS NULL
      WHEN 'dynamic' THEN (#{GENERATED_SHAPE}) AND
        CASE status
        WHEN 'answered' THEN selected_choice IS NOT NULL AND result IS NOT NULL
        ELSE selected_choice IS NULL AND result IS NULL
        END
      ELSE FALSE
      END) IS TRUE
    SQL
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE daily_recalls IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM daily_recalls WHERE source = 'dynamic' LIMIT 1")
      raise ActiveRecord::IrreversibleMigration,
        "daily_recalls holds generated records; retain the compatible recall schema and readers."
    end

    remove_check_constraint :daily_recalls, name: "daily_recalls_record_shape"
    add_check_constraint :daily_recalls, LEGACY_STATUS, name: "daily_recalls_status"
    change_column_null :daily_recalls, :selected_at, false
    change_column_null :daily_recalls, :exposed_at, false
    remove_column :daily_recalls, :question_payload
    remove_column :daily_recalls, :source
  end
end
