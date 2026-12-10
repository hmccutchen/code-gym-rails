class AllowCodeReviewTypesOnExerciseAdditions < ActiveRecord::Migration[8.1]
  CONSTRAINT = "exercise_additions_requested_variant".freeze
  TYPES = %w[application_code test_file schema_review multi_file].freeze
  EARLIER = %w[pr_review bug_hunt].freeze

  def up
    execute "SET LOCAL lock_timeout = '5s'"
    replace_constraint(EARLIER + TYPES)
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE exercise_additions IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM exercise_additions WHERE requested_variant IN (#{quoted(TYPES)}) LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain requests that name a Code Review type."
    end

    replace_constraint(EARLIER)
  end

  private

  def quoted(variants) = variants.map { |variant| connection.quote(variant) }.join(", ")

  def replace_constraint(variants)
    remove_check_constraint :exercise_additions, name: CONSTRAINT
    add_check_constraint :exercise_additions, "requested_variant IS NULL OR (kind = 'code_review' AND requested_variant IN (#{quoted(variants)}))",
                         name: CONSTRAINT
  end
end
