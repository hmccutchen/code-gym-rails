# Design notes: docs/code-notes/app/services/daily_recall_preparation.md
class DailyRecallPreparation
  ATTEMPTS = 2
  BUDGET = (ATTEMPTS * (CallProfiles.worst_case_seconds_for("generate_recall_question") +
                        CallProfiles.worst_case_seconds_for("judge_recall_question"))).seconds
  STALE_AFTER = BUDGET + DailyExercise::WRITE_MARGIN

  Provider = Data.define(:generate, :judge)
  Capture = Data.define(:recall_id, :question_id, :claim, :objective, :sections)

  def self.call(user_id:, exercise_id:, provider:)
    new(user_id, provider).call(exercise_id)
  end

  def initialize(user_id, provider)
    @user_id = user_id
    @provider = provider
  end

  def call(exercise_id)
    capture = with_owner { reserve(exercise_id) }
    return :skipped unless capture

    payload = released_on_failure(capture) { prepared_question(capture) }
    with_owner { commit(capture, payload) } || :skipped
  end

  private

  def with_owner
    User.transaction do
      @user = User.lock.find_by(id: @user_id)
      next unless @user

      Time.use_zone(@user.effective_time_zone) { yield }
    end
  end

  def reserve(exercise_id)
    exercise = @user.current_exercise&.tap(&:lock!)
    return unless exercise&.id == exercise_id && exercise.date == Date.current && !exercise.regenerating?
    return if exercise.daily_response&.practice_started? || @user.daily_recalls.exists?(date: Date.current)

    objective = pick(exercise)
    return unless objective

    recall = @user.daily_recalls.create!(daily_exercise: exercise, date: Date.current, source: "dynamic",
      question_id: SecureRandom.uuid, question_version: RecallGeneratedQuestion::VERSION, draft_scope: exercise.draft_scope,
      manifest_revision: exercise.manifest_revision, status: "running", selected_at: Time.current)
    Capture.new(recall_id: recall.id, question_id: recall.question_id, claim: recall.selected_at, objective: objective, sections: public_sections(exercise))
  end

  def pick(exercise)
    RecallObjectivePick.pick(objectives: RecallObjectives.for(@user), exercise_concepts: exercise.section_concepts.filter_map(&:last),
      finding_key: exercise.finding_target&.dig("finding_key"), history: RecallHistory.for(@user),
      encounters: RecallEncounters.for(@user, limit: RecallHistory::LIMIT))
  end

  def public_sections(exercise)
    exercise.active_section_keys.to_h { |key| [ key, ExerciseSection.section_without_answer_keys(exercise.problem_set.fetch(key, {})) ] }
  end

  def prepared_question(capture)
    ATTEMPTS.times do
      payload = @provider.generate.call(@user, objective: capture.objective, sections: capture.sections, question_id: capture.question_id)
      verdict = @provider.judge.call(@user, stem: payload["stem"], choices: payload["choices"], sections: capture.sections)
      return payload if verdict.accepts?(payload["correct_choice_id"])
    end
    Rails.logger.info("Recall question for user #{@user_id} failed its blind check twice")
    nil
  rescue ProviderError, SetupError => e
    Rails.logger.warn("Recall question for user #{@user_id} failed (#{ProviderFailure.classify(e)}): #{e.message}")
    nil
  end

  def released_on_failure(capture)
    yield
  rescue StandardError
    with_owner { commit(capture, nil) }
    raise
  end

  def commit(capture, payload)
    exercise = @user.current_exercise&.tap(&:lock!)
    recall = @user.daily_recalls.lock.find_by(id: capture.recall_id)
    return :superseded unless recall&.status == "running" && recall.selected_at == capture.claim

    if payload && still_current?(recall, exercise, capture.objective)
      recall.update!(status: "ready", question_payload: payload)
      :ready
    else
      recall.destroy!
      :released
    end
  end

  def still_current?(recall, exercise, objective)
    recall.snapshot_matches?(exercise) && !exercise.regenerating? && RecallObjectives.for(@user).include?(objective)
  end
end
