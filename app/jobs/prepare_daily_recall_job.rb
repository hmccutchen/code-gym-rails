class PrepareDailyRecallJob < ApplicationJob
  queue_as :provider_calls

  limits_concurrency key: ->(args) { "prepare_daily_recall/#{args[:user_id]}" }, to: 1, on_conflict: :discard,
                     duration: (DailyRecallPreparation::ATTEMPTS * (CallProfiles.worst_case_seconds_for("generate_recall_question") +
                                                                     CallProfiles.worst_case_seconds_for("judge_recall_question"))).seconds

  # The set is already saved, so a failed enqueue must not fail the job that saved it.
  def self.queue_for_new_set(user, exercise)
    return unless DynamicRecall.enabled?

    set(priority: JobPriority::BACKGROUND).perform_later(user_id: user.id, exercise_id: exercise.id)
  rescue SolidQueue::Job::EnqueueError, ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed => e
    Rails.logger.error("Could not queue a recall question for user #{user.id} on #{exercise.date}: #{e.class}")
  end

  def perform(user_id:, exercise_id:)
    return unless DynamicRecall.enabled?

    user = User.active.find_by(id: user_id)
    return unless user

    outcome = DailyRecallPreparation.call(user_id: user.id, exercise_id: exercise_id, provider: AiService.for(user).recall_question_provider)
    Rails.logger.info("Recall question for user #{user.id}: #{outcome}")
  rescue SetupError => e
    Rails.logger.error("Setup error preparing a recall question for user #{user_id}: #{e.message}")
  end
end
