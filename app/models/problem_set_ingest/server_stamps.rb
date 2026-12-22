# Design notes: docs/code-notes/app/models/problem_set_ingest.md
module ProblemSetIngest::ServerStamps
  private

  # First, since PR Review's check refuses a field it does not know; held here because later steps replace @problem_set.
  def take_reminder_claim!
    return unless @reminders && ExerciseSection.present?(@problem_set, @reminders.kind_key)

    section = @problem_set[@reminders.kind_key]
    @reminder_claim = section[ReminderOffer::FIELD]
    @problem_set = @problem_set.merge(@reminders.kind_key => section.except(ReminderOffer::FIELD))
  end

  # Every section, since an unrequested one can win its slot; runs before ground_code_review! restamps `source`.
  def strip_server_stamps!
    @problem_set.each_value { |section| section.except!(*ProblemSetIngest::SERVER_STAMPS) if section.is_a?(Hash) }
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

  def stamp_support_modes!
    @support_modes.each do |key, mode|
      section = @problem_set[key]
      section["support_mode"] = mode if section.is_a?(Hash)
    end
  end

  def stamp_reminders!
    return unless @reminders

    section = @problem_set[@reminders.kind_key]
    used = @reminders.used_in(section, @reminder_claim)
    section[ReminderOffer::FIELD] = used if used.any?
  end
end
