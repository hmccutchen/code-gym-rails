module ApiKeysHelper
  def setup_regular_kinds
    @setup_regular_kinds ||= DailyKinds.for(current_user)
  end

  def setup_optional_kind_groups
    @setup_optional_kind_groups ||= ExerciseSection::Families.group(ExerciseSection.all & ExerciseSection.rotatable(daily: setup_regular_kinds))
  end

  def setup_weight_index(kind)
    KindPreferences::MULTIPLIERS.index(setup_kind_preferences.multiplier_for(kind))
  end

  def setup_kind_excluded?(kind)
    setup_kind_preferences.excluded?(kind)
  end

  private

  def setup_kind_preferences
    @setup_kind_preferences ||= KindPreferences.for(current_user)
  end
end
