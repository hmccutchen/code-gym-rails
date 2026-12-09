class AddRequestedVariantToExerciseAdditions < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :exercise_additions, :requested_variant, :string
    add_check_constraint :exercise_additions, "requested_variant IS NULL OR (kind = 'code_review' AND requested_variant = 'pr_review')",
      name: "exercise_additions_requested_variant"
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE exercise_additions IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM exercise_additions WHERE requested_variant IS NOT NULL LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain requested variants on exercise additions."
    end

    remove_column :exercise_additions, :requested_variant
  end
end
