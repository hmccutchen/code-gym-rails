class CreateDailyRecalls < ActiveRecord::Migration[8.1]
  def change
    create_table :daily_recalls do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :daily_exercise, null: false, foreign_key: true
      t.date :date, null: false
      t.string :question_id, null: false
      t.integer :question_version, null: false
      t.string :status, null: false, default: "offered"
      t.string :selected_choice
      t.string :result
      t.string :draft_scope, null: false
      t.integer :manifest_revision, null: false
      t.datetime :selected_at, null: false
      t.datetime :exposed_at, null: false
      t.datetime :completed_at
      t.timestamps
      t.index %i[user_id date], unique: true
      t.check_constraint "status IN ('offered', 'answered', 'uncertain', 'skipped', 'invalidated')", name: "daily_recalls_status"
      t.check_constraint "result IS NULL OR result IN ('correct', 'incorrect')", name: "daily_recalls_result"
      t.check_constraint "question_version > 0 AND manifest_revision > 0", name: "daily_recalls_versions"
    end
  end
end
