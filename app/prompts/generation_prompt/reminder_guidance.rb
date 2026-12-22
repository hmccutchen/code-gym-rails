# Design notes: docs/code-notes/app/prompts/generation_prompt/reminder_guidance.md
module GenerationPrompt::ReminderGuidance
  MAX_BLOCK_CHARS = 3_000

  KIND_RULES = {
    "misconception" => "- A misconception: build a task where holding it leads to a wrong answer, so solving the task corrects it. " \
                       "The section's concept must be the reminder's concept.",
    "concept"       => "- A concept: give the engineer a task that practises it. When the section has no assigned concept, make the " \
                       "reminder's concept the section's concept.",
    "term"          => "- A term: use it, spelled as listed, in the section's scenario or question, where it naturally belongs, with " \
                       "enough context for the engineer to learn its meaning from the exercise."
  }.freeze

  def self.render(offer)
    return "" unless offer

    <<~TEXT.chomp


      Saved reminders of what this engineer asked or got wrong, for the "#{offer.kind_key}" section:
      #{offer.entries.map { |reminder| entry(reminder) }.join("\n")}
      How to use the saved reminders:
      - Read all of them first, then choose only what truly fits this exercise. Using none is a good answer. Never force one in.
      - Use at most #{ReminderOffer::MAX_SHAPING} misconception or concept reminder and at most #{ReminderOffer::MAX_TERMS} terms.
      #{KIND_RULES.values_at(*offer.kinds).join("\n")}
      - The section's assigned concept, format, level and difficulty win over any reminder.
      - Never quote a reminder, mention that one exists, or give its point away in the hint, the scaffold or any other prose.
      - List the references you used in the section's "#{ReminderOffer::FIELD}" array, such as ["R1"]. Return [] when you used none.
    TEXT
  end

  def self.schema(fragment, kind, offer)
    return fragment unless offer && offer.kind_key == kind.key

    close = fragment[/\s*\}\z/] or raise ArgumentError, "The #{kind.key} schema has no closing brace to add #{ReminderOffer::FIELD} before"
    %(#{fragment.delete_suffix(close)},\n    "#{ReminderOffer::FIELD}": ["string — the reference of a saved reminder this section used"]#{close})
  end

  def self.entry(reminder)
    saved = [ ("Term: #{reminder[:term]}" if reminder[:term]), reminder[:label] ].compact.join("\n")
    UserText.labelled("- #{reminder[:ref]}. kind: #{reminder[:kind]}, concept: #{reminder[:concept]}. What was saved:", saved)
  end
  private_class_method :entry
end
