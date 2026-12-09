class CreateReviewObjections < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    create_table :review_objections do |t|
      t.references :daily_response, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :section_key, null: false
      t.integer :missed_index, null: false
      t.string :graded_rating, null: false
      t.text :graded_claim, null: false
      t.text :body, null: false
      t.datetime :created_at, null: false
      t.index %i[daily_response_id section_key missed_index], name: "index_review_objections_on_claim"
      t.check_constraint "section_key ~ '[^[:space:]]'", name: "review_objections_section"
      t.check_constraint "missed_index >= 0", name: "review_objections_missed_index"
      t.check_constraint "graded_rating IN ('beginner','developing','solid','strong')", name: "review_objections_graded_rating"
      t.check_constraint "graded_claim ~ '[^[:space:]]'", name: "review_objections_graded_claim"
      t.check_constraint "body ~ '[^[:space:]]' AND char_length(body) <= 1000", name: "review_objections_body"
    end
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE review_objections IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM review_objections LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain review_objections containing learner history."
    end

    drop_table :review_objections
  end
end
