# Design notes: docs/code-notes/app/services/practice_generation/reminders.md
class PracticeGeneration::Reminders
  FIELDS = %i[id kind concept bucket term label expires_on].freeze

  def self.capture(user, date:)
    return [] unless LearnerNotes.on_for?(user)

    items = LearnerItem.listed_open(user, today: date).to_a
    paused = items.any? ? PracticeGeneration.paused_concepts(user) : []
    items.map { |item| FIELDS.index_with { |field| item.public_send(field) }.merge(paused: paused.include?([ item.bucket, item.concept ])) }
  end

  # The caller holds the user row lock and is inside the transaction that saves the set.
  def self.close_used!(user, use, date:)
    return {} unless use

    { "reminders" => { "offered" => use.offered, "used" => LearnerItem.close_used!(user, use.ids, on: date) } }
  end
end
