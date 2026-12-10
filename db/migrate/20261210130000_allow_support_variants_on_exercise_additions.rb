class AllowSupportVariantsOnExerciseAdditions < ActiveRecord::Migration[8.1]
  CONSTRAINT = "exercise_additions_requested_variant".freeze
  CODE_REVIEW = %w[pr_review bug_hunt application_code test_file schema_review multi_file].freeze
  SUPPORT = {
    "system_design" => %w[system_design_guided system_design_independent],
    "debugging" => %w[debugging_guided debugging_independent]
  }.freeze

  def up
    execute "SET LOCAL lock_timeout = '5s'"
    replace_constraint({ "code_review" => CODE_REVIEW }.merge(SUPPORT))
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE exercise_additions IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM exercise_additions WHERE requested_variant IN (#{quoted(SUPPORT.values.flatten)}) LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain requests that name a Guided or Independent variant."
    end

    replace_constraint({ "code_review" => CODE_REVIEW })
  end

  private

  def quoted(values) = values.map { |value| connection.quote(value) }.join(", ")

  def replace_constraint(variants_by_kind)
    allowed = variants_by_kind.map { |kind, variants| "(kind = #{connection.quote(kind)} AND requested_variant IN (#{quoted(variants)}))" }
    remove_check_constraint :exercise_additions, name: CONSTRAINT
    add_check_constraint :exercise_additions, "requested_variant IS NULL OR #{allowed.join(' OR ')}", name: CONSTRAINT
  end
end
