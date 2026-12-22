module LearnerNotes
  def self.offered_to?(user) = user.api_key_present?

  def self.on_for?(user) = offered_to?(user) && user.learner_notes_enabled?
end
