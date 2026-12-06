module ScheduledGeneration
  START_HOUR = 8

  def self.users
    active = User.active.where.not(api_keys: nil).where(paused_generation_at: nil)
    active.where(generation_account_failures: KeyHold::COVERED_COUNTS).or(active.where.not(ai_model_preferences: nil))
  end

  def self.due?(user, at: Time.current)
    local = at.in_time_zone(user.effective_time_zone)
    local.on_weekday? && local.hour >= START_HOUR && !user.generation_key_held?
  end
end
