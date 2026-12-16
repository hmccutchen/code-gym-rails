# Design notes: docs/code-notes/app/models/section_kind_settings.md
class SectionKindSettings
  FIELDS = %i[section_kind_weights excluded_section_kinds section_kind_levels locked_section_kinds daily_section_kinds section_kind_variants
              section_kind_support_modes].freeze

  # A worker that booted before a column's migration lacks that attribute until it restarts.
  def self.for(user)
    loaded = FIELDS.select { |field| user.has_attribute?(field) }
    new(**loaded.index_with { |field| user.public_send(field) },
        stored: loaded.index_with { |field| user.attribute_in_database(field.to_s) })
  end

  def initialize(stored: {}, **values)
    values.assert_valid_keys(*FIELDS)
    @values = values
    @stored = stored
  end

  def changed?(*fields) = (fields.presence || FIELDS).any? { |field| @values[field] != @stored[field] }

  def problems
    [ *(weight_problems if changed?(:section_kind_weights)),
      *(exclusion_problems if changed?(:excluded_section_kinds)),
      *(daily_kind_problems if changed?(:daily_section_kinds)),
      *(level_problems if changed?(:section_kind_levels)),
      *(lock_problems if changed?(:locked_section_kinds)),
      *(locks_without_levels if changed?(:section_kind_levels, :locked_section_kinds)),
      *(variant_problems if changed?(:section_kind_variants)),
      *(support_mode_problems if changed?(:section_kind_support_modes)) ]
  end

  # attrs is a save's posted fields; each stored weight and Skip for a kind the page left without a frequency row is merged back in.
  def keep_unrendered(attrs, rendered_frequency_keys = nil)
    weighted = rotatable_keys
    weighted &= rendered_frequency_keys if rendered_frequency_keys
    keep_hidden(attrs, :section_kind_weights, weights.except(*weighted))
    keep_hidden(attrs, :excluded_section_kinds, excluded - weighted)
    keep_hidden(attrs, :section_kind_variants, variants.except(*ExerciseSection.all.select(&:type_control?).map(&:key)))
    keep_hidden(attrs, :section_kind_support_modes, support_modes.except(*ExerciseSection.all.select(&:support_choice_apart?).map(&:key)))
    attrs
  end

  def daily = pair

  def pair = DailyKinds.pair_of(@values[:daily_section_kinds])

  private

  def weights = @values[:section_kind_weights]

  def excluded = @values[:excluded_section_kinds]

  def levels = @values[:section_kind_levels]

  def locked = @values[:locked_section_kinds]

  def variants = @values[:section_kind_variants].is_a?(Hash) ? @values[:section_kind_variants] : {}

  def support_modes = @values[:section_kind_support_modes].is_a?(Hash) ? @values[:section_kind_support_modes] : {}

  def rotatable_keys = ExerciseSection.rotatable(daily: daily).map(&:key)

  def weight_problems
    return [ [ :section_kind_weights, "must be an object" ] ] unless weights.is_a?(Hash)

    changed_entries(:section_kind_weights).flat_map do |key, value|
      [ ([ :section_kind_weights, "names an unknown section kind: #{key}" ] if rotatable_keys.exclude?(key)),
        ([ :section_kind_weights, "has an unsupported weight for #{key}, which must be one of #{KindPreferences::MULTIPLIERS.join(', ')}" ] if KindPreferences::MULTIPLIERS.exclude?(value)) ].compact
    end
  end

  def exclusion_problems
    return [ [ :excluded_section_kinds, "must be a list" ] ] unless excluded.is_a?(Array)

    (excluded - Array(@stored[:excluded_section_kinds]) - rotatable_keys).map do |key|
      [ :excluded_section_kinds, "names an unknown section kind: #{key}" ]
    end
  end

  def daily_kind_problems
    DailyKinds.problems_with(@values[:daily_section_kinds]).map { |problem| [ :daily_section_kinds, problem ] }
  end

  def level_problems
    return [ [ :section_kind_levels, "must be an object" ] ] unless levels.is_a?(Hash)

    levels.flat_map do |key, value|
      [ ([ :section_kind_levels, "names an unknown section kind: #{key}" ] if ExerciseSection.offered_keys.exclude?(key)),
        ([ :section_kind_levels, "has an unsupported level for #{key}, which must be one of #{KindDifficulty::LEVELS.join(', ')}" ] if KindDifficulty::LEVELS.exclude?(value)) ].compact
    end
  end

  def lock_problems
    return [ [ :locked_section_kinds, "must be a list" ] ] unless locked.is_a?(Array)

    (locked - ExerciseSection.offered_keys).map { |key| [ :locked_section_kinds, "names an unknown section kind: #{key}" ] }
  end

  def locks_without_levels
    return [] unless locked.is_a?(Array) && levels.is_a?(Hash)

    (locked - levels.keys).map { |key| [ :locked_section_kinds, "locks #{key} without a difficulty target" ] }
  end

  def variant_problems
    return [ [ :section_kind_variants, "must be an object" ] ] unless @values[:section_kind_variants].is_a?(Hash)

    changed_entries(:section_kind_variants).filter_map do |key, value|
      next if ExerciseSection.find(key)&.standing_variant(value)

      [ :section_kind_variants, "names a type #{key} does not offer: #{value}" ]
    end
  end

  def support_mode_problems
    return [ [ :section_kind_support_modes, "must be an object" ] ] unless @values[:section_kind_support_modes].is_a?(Hash)

    changed_entries(:section_kind_support_modes).filter_map do |key, value|
      kind = ExerciseSection.find(key)
      next if kind&.support_choice_apart? && kind.support_mode?(value)

      [ :section_kind_support_modes, "names a support mode #{key} does not offer here: #{value}" ]
    end
  end

  def changed_entries(field)
    stored = @stored[field].is_a?(Hash) ? @stored[field] : {}
    @values[field].reject { |key, value| stored.key?(key) && stored[key] == value }
  end

  def keep_hidden(attrs, field, hidden)
    return unless attrs.key?(field)

    known = ExerciseSection.keys
    attrs[field] = hidden.is_a?(Hash) ? hidden.slice(*known).merge(attrs[field]) : attrs[field] | (hidden & known)
  end
end
