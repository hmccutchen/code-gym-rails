class AllowPatternAndArchitectureSupportVariants < ActiveRecord::Migration[8.1]
  CONSTRAINT = "exercise_additions_requested_variant".freeze
  EARLIER = {
    "code_review" => %w[pr_review bug_hunt application_code test_file schema_review multi_file],
    "system_design" => %w[system_design_guided system_design_independent],
    "debugging" => %w[debugging_guided debugging_independent]
  }.freeze
  ADDED = {
    "pattern" => %w[pattern_guided pattern_independent],
    "architecture" => %w[architecture_guided architecture_independent]
  }.freeze

  def up
    execute "SET LOCAL lock_timeout = '5s'"
    replace_constraint(EARLIER.merge(ADDED))
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE exercise_additions IN ACCESS EXCLUSIVE MODE"
    if select_value("SELECT 1 FROM exercise_additions WHERE requested_variant IN (#{quoted(ADDED.values.flatten)}) LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Retain requests that name a Pattern or Architecture variant."
    end

    replace_constraint(EARLIER)
  end

  private

  def quoted(values) = values.map { |value| connection.quote(value) }.join(", ")

  def replace_constraint(variants_by_kind)
    allowed = variants_by_kind.map { |kind, variants| "(kind = #{connection.quote(kind)} AND requested_variant IN (#{quoted(variants)}))" }
    remove_check_constraint :exercise_additions, name: CONSTRAINT
    add_check_constraint :exercise_additions, "requested_variant IS NULL OR #{allowed.join(' OR ')}", name: CONSTRAINT
  end
end
