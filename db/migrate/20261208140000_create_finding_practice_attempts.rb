class CreateFindingPracticeAttempts < ActiveRecord::Migration[8.1]
  def up
    create_table :finding_practice_attempts do |t|
      t.references :finding_practice, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.string :status, null: false
      t.string :language, null: false
      t.datetime :claimed_at
      t.jsonb :artifact
      t.jsonb :target
      t.string :answer, limit: 12_000
      t.jsonb :result
      t.timestamps
      t.check_constraint "status IN ('generating','generation_failed','ready','grading','grading_failed','completed')", name: "finding_attempts_status"
      t.check_constraint "(claimed_at IS NOT NULL) = (status IN ('generating','grading'))", name: "finding_attempts_claim"
      t.check_constraint <<~SQL.squish, name: "finding_attempts_artifact"
        (CASE WHEN status IN ('generating','generation_failed') THEN artifact IS NULL AND target IS NULL
         ELSE jsonb_typeof(artifact) = 'object' AND artifact <> '{}'::jsonb AND jsonb_typeof(target) = 'object' AND target <> '{}'::jsonb END) IS TRUE
      SQL
      t.check_constraint <<~SQL.squish, name: "finding_attempts_answer"
        (CASE WHEN status IN ('grading','grading_failed','completed') THEN answer ~ '[^[:space:]]' ELSE answer IS NULL END) IS TRUE
      SQL
      t.check_constraint <<~SQL.squish, name: "finding_attempts_result"
        (CASE WHEN status = 'completed' THEN jsonb_typeof(result) = 'object' AND result <> '{}'::jsonb ELSE result IS NULL END) IS TRUE
      SQL
    end
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE finding_practice_attempts IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM finding_practice_attempts LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain finding_practice_attempts containing learner work."
    end

    drop_table :finding_practice_attempts
  end
end
