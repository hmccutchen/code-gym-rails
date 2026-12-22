# Design notes: docs/code-notes/app/models/reminder_offer.md
class ReminderOffer::Readable
  def initialize(plan, kind, adjustment)
    @plan = plan
    @kind = kind
    @adjustment = adjustment
  end

  def reads?(reminder) = open? && (reminder[:kind] == ReminderOffer::TERM || shapes?(reminder))

  def rank(reminder)
    [ assigned?(reminder) ? 0 : 1, ReminderOffer::KINDS.index(reminder[:kind]), reminder[:expires_on], reminder[:id] ]
  end

  private

  def open? = @plan.finding_source.nil? && !retention_check?

  def retention_check?
    return @plan.assignments.dig(@kind.key, :reason) == "retention" if @adjustment

    (@kind.fourth? ? @plan.fourth_due_checks : @plan.due_checks).any?
  end

  def shapes?(reminder)
    return false if reminder[:paused]
    return !@plan.assigned_objective? unless @adjustment

    @adjustment[:mode] == "normal" && @adjustment[:gap].blank? && (@adjustment[:concept].nil? || assigned?(reminder))
  end

  def assigned?(reminder)
    !@adjustment.nil? && @adjustment.values_at(:concept, :bucket) == reminder.values_at(:concept, :bucket)
  end
end
