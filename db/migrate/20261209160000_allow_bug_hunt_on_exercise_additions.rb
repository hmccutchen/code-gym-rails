class AllowBugHuntOnExerciseAdditions < ActiveRecord::Migration[8.1]
  CONSTRAINT = "exercise_additions_requested_variant".freeze

  def up
    execute "SET LOCAL lock_timeout = '5s'"
    replace_constraint("requested_variant IN ('pr_review', 'bug_hunt')")
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE exercise_additions IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM exercise_additions WHERE requested_variant = 'bug_hunt' LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain Bug Hunt requests on exercise additions."
    end

    replace_constraint("requested_variant = 'pr_review'")
  end

  private

  def replace_constraint(variants)
    remove_check_constraint :exercise_additions, name: CONSTRAINT
    add_check_constraint :exercise_additions, "requested_variant IS NULL OR (kind = 'code_review' AND #{variants})", name: CONSTRAINT
  end
end
