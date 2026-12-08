class CreateFindingPractices < ActiveRecord::Migration[8.1]
  def up
    create_table :finding_practices do |t|
      t.references :source_response, null: false, foreign_key: { to_table: :daily_responses }, index: false
      t.string :section_key, null: false
      t.integer :essential_index, null: false
      t.string :finding_key, limit: 64, null: false
      t.string :concept, null: false
      t.string :bucket, null: false
      t.integer :criterion_version, null: false
      t.string :criterion, limit: 240, null: false
      t.string :finding_text, limit: 400, null: false
      t.string :artifact_quote, limit: 240, null: false
      t.string :answer_quote, limit: 240, null: false
      t.string :status, null: false
      t.datetime :scheduled_at
      t.timestamps
      t.index %i[source_response_id section_key], unique: true, name: "index_finding_practices_on_source"
      t.check_constraint "essential_index >= 0 AND criterion_version > 0", name: "finding_practices_identity"
      t.check_constraint "status IN ('available', 'scheduled', 'deferred', 'dismissed', 'cancelled', 'resolved')", name: "finding_practices_status"
      t.check_constraint "status <> 'scheduled' OR scheduled_at IS NOT NULL", name: "finding_practices_scheduled_at"
    end
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE finding_practices IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM finding_practices LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain finding_practices with learner records."
    end

    drop_table :finding_practices
  end
end
