# Design notes: docs/code-notes/app/models/problem_set_ingest.md
module ProblemSetIngest::ServerStamps
  private

  # Every section, since an unrequested one can win its slot; runs before ground_code_review! restamps `source`.
  def strip_server_stamps!
    claim = reminder_section[ReminderOffer::FIELD]
    @problem_set.each_value { |section| section.except!(*ProblemSetIngest::SERVER_STAMPS) if section.is_a?(Hash) }
    stamp_reminders!(claim)
  end

  # Runs after normalize_concepts!, since `eased` depends on the concept the set will carry.
  def stamp_pitched_rungs!
    return if @pitched_at.nil?

    @problem_set.each do |key, section|
      next unless section.is_a?(Hash) && @pitched_at.key?(key)

      section["pitched_at"] = @pitched_at.fetch(key)
      if (adjustment = @assignments[key])
        mode = adjustment.fetch(:mode)
        raise ArgumentError, "Invalid practice adjustment" unless PracticeSchedule::Note::ADJUSTMENTS.include?(mode) &&
          adjustment.fetch(:eased) == (mode == "simplified")

        section["practice_adjustment"] = mode
        section["eased"] = true if adjustment.fetch(:eased)
      else
        section["eased"] = true if @eased_for.fetch(key, []).include?(section["concept"])
      end
    end
  end

  def supported_mode?(key, mode) = ExerciseSection.for(key).support_mode?(mode)

  def stamp_support_modes!
    @support_modes.each do |key, mode|
      section = @problem_set[key]
      section["support_mode"] = mode if section.is_a?(Hash)
    end
  end

  def reminder_section
    section = @problem_set[@reminders.kind_key] if @reminders
    section.is_a?(Hash) ? section : {}
  end

  def stamp_reminders!(claim)
    used = @reminders&.used_in(reminder_section, claim)
    reminder_section[ReminderOffer::FIELD] = used if used.present?
  end
end
