# Design notes: docs/code-notes/app/services/judged_generation.md
module JudgedGeneration::ReminderClaims
  private

  def take_reminder_claims(set)
    @reminder_claims = {}
    set.each { |key, section| take_reminder_claim(key, section) }
  end

  def take_reminder_claim(key, section)
    @reminder_claims[key] = section.delete(ReminderOffer::FIELD)
    section
  end

  def reminders_used(set)
    offer = @draft.reminders
    offer&.use(offer.used_in(set[offer.kind_key], @reminder_claims[offer.kind_key]))
  end
end
