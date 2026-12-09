# Design notes: docs/code-notes/app/models/training_focus.md
class TrainingFocus
  TOPICS = %w[testing reliability performance maintainability].freeze

  def self.selected(user) = topic_for(user.focus_areas)

  def self.topic_for(areas)
    areas.first if areas.is_a?(Array) && areas.size == 1 && TOPICS.include?(areas.first)
  end

  def self.baseline(user)
    state = [ "training focus", user.id, user.focus_areas, user.training_focus_revision ]
    OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, state.to_json)
  end

  def self.update(user_id:, topic:, baseline:)
    User.transaction do
      owner = User.active.lock.find_by(id: user_id)
      next :deleted unless owner
      next :invalid unless topic == "" || TOPICS.include?(topic)
      next :stale unless baseline.is_a?(String) && ActiveSupport::SecurityUtils.secure_compare(baseline, self.baseline(owner))

      areas = topic.empty? ? [] : [ topic ]
      next :unchanged if areas == owner.focus_areas

      owner.update!(focus_areas: areas, training_focus_revision: owner.training_focus_revision + 1)
      :saved
    end
  end
end
