module ExerciseAdditionLifecycle
  def self.claim_key(exercise) = "exercise_addition/#{exercise.id}"

  def self.current?(user, exercise)
    Time.use_zone(user.effective_time_zone) do
      user.current_exercise(held: false)&.id == exercise.id
    end
  end

  def self.with_locked(exercise)
    return unless exercise

    User.transaction do
      user = User.active.lock.find_by(id: exercise.user_id)
      current = user&.daily_exercises&.find_by(id: exercise.id)
      next unless current

      current.with_response_locked { |response| yield user, current, response }
    end
  end

  def self.recover!(exercise)
    return :unchanged unless exercise.exercise_additions.active.first&.expired?

    result = :deleted
    held = AdvisoryLock.hold(claim_key(exercise)) do
      with_locked(exercise) { |_user, current, _response| result = recover_locked!(current) }
    end
    held ? result : :busy
  end

  def self.recover_locked!(exercise)
    addition = exercise.exercise_additions.active.lock.first
    return :unchanged unless addition&.expired?

    addition.expire!
    :recovered
  end

  def self.fail!(addition, claim:)
    with_locked(addition.daily_exercise) do |user, exercise, _response|
      failed = exercise.exercise_additions.lock.find_by(id: addition.id)&.fail_claim!(claim)
      yield user if failed && block_given?
      failed
    end
  end
end
