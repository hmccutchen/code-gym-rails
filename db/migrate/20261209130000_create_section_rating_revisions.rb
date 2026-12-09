class CreateSectionRatingRevisions < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    create_table :section_rating_revisions do |t|
      t.references :daily_response, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :section_key, null: false
      t.string :rating, null: false
      t.datetime :created_at, null: false
      t.index %i[daily_response_id section_key created_at id], name: "index_section_rating_revisions_on_history"
      t.check_constraint "section_key ~ '[^[:space:]]'", name: "section_rating_revisions_section"
      t.check_constraint "rating IN ('too_easy','right_level','too_hard')", name: "section_rating_revisions_rating"
    end
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE section_rating_revisions IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM section_rating_revisions LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain section_rating_revisions containing learner history."
    end

    drop_table :section_rating_revisions
  end
end
