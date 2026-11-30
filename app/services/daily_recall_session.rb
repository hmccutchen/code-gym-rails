class DailyRecallSession
  HISTORY_LIMIT = 180
  Outcome = Data.define(:status, :payload)

  def self.offer(user:, draft_scope:)
    new(user.id).offer(draft_scope)
  end

  def self.complete(user:, id:, date:, status:, choice_id: nil)
    new(user.id).complete(id: id, date: date, status: status, choice_id: choice_id)
  end

  def initialize(user_id)
    @user_id = user_id
  end

  def offer(draft_scope)
    with_owner do
      exercise = current_exercise
      next outcome(:omitted) unless exercise && !exercise.regenerating?
      next outcome(:stale) unless exercise.draft_scope == draft_scope.to_s

      recall = @user.daily_recalls.lock.find_by(date: Date.current)
      next outcome(:completed) if recall && !recall.offered?
      if practice_started?(exercise)
        recall&.finish!(status: "skipped")
        next outcome(recall ? :completed : :omitted)
      end
      question = recall ? RecallQuestionBank.find(recall.question_id, recall.question_version) : select_question(exercise)
      next omitted_offer(recall) unless question && safe_now?(question, exercise, recall)

      recall ||= record_offer(question, exercise)
      outcome(:offered, recall: { id: recall.id, date: recall.date.iso8601, question: question.public_payload })
    end
  end

  def complete(id:, date:, status:, choice_id: nil)
    with_owner do
      next outcome(:stale) unless date.to_s == Date.current.iso8601

      exercise = current_exercise
      recall = @user.daily_recalls.lock.find_by(id: id, date: Date.current)
      next outcome(:not_found) unless recall

      question = RecallQuestionBank.find(recall.question_id, recall.question_version)
      next outcome(:invalid) unless valid_completion?(status, choice_id, question)

      if recall.offered?
        completion = completion_status(status, exercise, recall, question)
        recall.finish!(status: completion, question: question, choice_id: choice_id)
      end
      completed_outcome(recall, question, exercise, feedback: status != "skipped")
    end
  end

  private

  def with_owner
    User.transaction do
      @user = User.lock.find_by(id: @user_id)
      next outcome(:not_found) unless @user

      Time.use_zone(@user.effective_time_zone) { yield }
    end
  end

  def current_exercise
    @user.todays_or_held_exercise&.tap(&:lock!)
  end

  def practice_started?(exercise)
    response = exercise.daily_response
    response && (response.submitted? || response.answers.values.any?(&:present?) || response.section_ratings.present?)
  end

  def valid_completion?(status, choice_id, question)
    DailyRecall::COMPLETIONS.include?(status) && (status != "answered" || question&.choice?(choice_id))
  end

  def completion_status(status, exercise, recall, question)
    return "skipped" if status == "skipped"
    return "invalidated" unless safe_now?(question, exercise, recall)
    return "skipped" if practice_started?(exercise)

    status
  end

  def safe_now?(question, exercise, recall)
    question && exercise && !exercise.regenerating? &&
      ConceptBucket.slice_for(@user.language).include?(question.bucket) &&
      (!recall || recall.daily_exercise_id == exercise.id) && RecallSafety.safe?(question, exercise)
  end

  def omitted_offer(recall)
    recall&.finish!(status: "invalidated")
    outcome(recall ? :completed : :omitted)
  end

  def record_offer(question, exercise)
    @user.daily_recalls.create!(daily_exercise: exercise, date: Date.current,
      question_id: question.id, question_version: question.version, draft_scope: exercise.draft_scope,
      manifest_revision: exercise.manifest_revision, selected_at: Time.current, exposed_at: Time.current)
  end

  def completed_outcome(recall, question, exercise, feedback:)
    payload = { status: recall.status, result: recall.result }
    if feedback && %w[answered uncertain].include?(recall.status) && safe_now?(question, exercise, recall) && !practice_started?(exercise)
      payload[:explanation] = question.explanation
    end
    Outcome.new(status: :completed, payload: payload)
  end

  def select_question(exercise)
    questions = RecallQuestionBank.all.select { |question| RecallSafety.safe?(question, exercise) }
    return if questions.empty?

    RecallSelection.pick(questions: questions, encounters: encounters, history: history)
  end

  def encounters
    buckets = ConceptBucket.slice_for(@user.language)
    prior = @user.daily_responses.where("date < ? AND submitted_at < ?", Date.current, Date.current.beginning_of_day)
      .includes(:daily_exercise).order(date: :desc, id: :desc).limit(HISTORY_LIMIT)
    prior.each_with_object({}) do |response, found|
      next unless response.concept_tags.is_a?(Hash) && response.answers.is_a?(Hash) && response.daily_exercise&.problem_set.is_a?(Hash)

      response.answered_concept_tags.each do |kind, concept|
        bucket = ConceptBucket.for(kind, response.daily_exercise.language)
        next unless buckets.include?(bucket) && ConceptBucket.valid_kind_identity?(kind: kind, concept: concept, bucket: bucket)

        identity = [ concept, bucket ]
        found[identity] = [ found[identity], response.date ].compact.min
      end
    end
  end

  def history
    fields = %i[question_id question_version date status result]
    @user.daily_recalls.where("date < ?", Date.current).order(date: :desc).limit(HISTORY_LIMIT)
      .pluck(*fields).map do |values|
        row = fields.zip(values).to_h
        question = RecallQuestionBank.find(row[:question_id], row[:question_version])
        row.merge(concept: question&.concept, bucket: question&.bucket)
      end
  end

  def outcome(status, **payload)
    Outcome.new(status: status, payload: { status: status.to_s, **payload })
  end
end
