# Design notes: docs/code-notes/app/jobs/regenerate_exercise_job.md
class RegenerateExerciseJob < ApplicationJob
  queue_as :provider_calls

  def perform(user_id:, exercise_id:)
    user = User.active.find_by(id: user_id)
    return unless user

    Time.use_zone(user.effective_time_zone) { unless_account_deleted(user) { regenerate(user, exercise_id) } }
  end

  private

  def regenerate(user, exercise_id)
    exercise = user.daily_exercises.find_by(id: exercise_id)
    return unless exercise&.regenerating_since

    # The claim's timestamp is this worker's token; a cleared and retaken claim is present but not ours.
    claim = exercise.regenerating_since
    provider_state = PracticeGeneration::ProviderState.capture(user)
    service = AiService.for(user)
    context = PracticeGeneration.capture(user, date: exercise.date, replacing: exercise)
    generated = generate(service, user, exercise.language, GenerationDeadline.new(claim + DailyExercise::REGENERATION_DEADLINE), context)
    result = PracticeGeneration.commit_replacement(user, exercise: exercise, claim: claim, context: context,
      judged: generated, drafted_by: service)
    kept_for = result.status unless result.status == :saved

    if kept_for == :superseded
      exercise.release_regenerating!(claim)
      return keep_superseded_set(user)
    end
    return keep_reviewed_set(user, exercise, kept_for, claim) if kept_for

    provider_state.record_success(user)
    GenerateConceptReferenceJob.queue_for_new_set(user, result.exercise)
    Rails.logger.info("Regenerated exercise for user #{user.id} on #{Date.current}")
  rescue ProviderError::AllSectionsRejectedError => e
    release_after_failure(e, user, exercise, claim) { record_quality_failure(user, provider_state) }
  rescue ProviderError, SetupError => e
    release_after_failure(e, user, exercise, claim) { record_provider_failure(user, e, provider_state) }
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
    release_after_failure(e, user, exercise, claim) { user.record_generation_message!("Generation returned an unusable set — try again.") }
  end

  def generate(service, user, language, deadline, context)
    service.generate_judged_exercise(user, language: language, deadline: deadline, schedule_context: context)
  end

  KEPT_SET_MESSAGES = {
    all_rejected: "every section of the new set failed its quality check, so today's set was kept.",
    reviewed:     "your review landed first, and replacing a reviewed set would discard it — today's reviewed set was kept.",
    reviewing:    "a review was running for today's set, so it was kept rather than replaced mid-review."
  }.freeze

  def keep_superseded_set(user)
    Rails.logger.info("Regeneration inputs or claim for user #{user.id} on #{Date.current} changed under the call; discarded the regenerated one")
  end

  def keep_reviewed_set(user, exercise, kept_for, claim)
    Rails.logger.info("Kept today's set (#{kept_for}) for user #{user.id} on #{Date.current}; discarded the regenerated one")
    release(user, exercise, claim) { user.record_generation_message!(KEPT_SET_MESSAGES.fetch(kept_for)) }
  end

  def record_provider_failure(user, error, provider_state)
    provider_state.report_failure(user) { user.record_generation_failure!(error, counts_toward_key_hold: false) }
  end

  def record_quality_failure(user, provider_state)
    notice = -> { user.record_generation_message!(KEPT_SET_MESSAGES.fetch(:all_rejected)) }
    provider_state.report_failure(user, when_changed: notice, &notice)
  end

  def release_after_failure(error, user, exercise, claim, &)
    Rails.logger.error("Failed to regenerate exercise for user #{user.id}: #{error.message}")
    release(user, exercise, claim, &)
  end

  # regenerated_at stays untouched so a failed attempt doesn't use up the day's one regeneration.
  def release(user, exercise, claim)
    user.with_lock { yield if exercise&.release_regenerating!(claim) }
  end
end
