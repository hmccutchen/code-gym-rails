class ImmediateFindingPractice
  Outcome = Data.define(:status, :attempt, :error)

  def self.start(user:, response_id:, section_key:, finding_key:)
    new(user, response_id: response_id, section_key: section_key, finding_key: finding_key).run(:start)
  end

  def self.submit(user:, attempt_id:, answer:)
    new(user, attempt_id: attempt_id).run(:submit, answer: answer)
  end

  def self.retry(user:, attempt_id:)
    new(user, attempt_id: attempt_id).run(:retry)
  end

  def self.retryable?(attempt) = attempt.retryable?

  def initialize(user, attempt_id: nil, response_id: nil, section_key: nil, finding_key: nil)
    @user_id, @attempt_id, @response_id, @section_key, @finding_key = user.id, attempt_id, response_id, section_key, finding_key
  end

  def run(action, answer: nil)
    prior = with_locked_source { |response| capture(response, action, answer) }
    prior || perform
  end

  private

  def with_locked_source
    User.transaction do
      @owner = User.active.lock.find(@user_id)
      if @attempt_id && !@response_id
        saved = @owner.finding_practice_attempts.find(@attempt_id).finding_practice
        @response_id, @section_key = saved.source_response_id, saved.section_key
      end
      original = @owner.daily_responses.find(@response_id)
      @owner.daily_exercises.find(original.daily_exercise_id).with_response_locked do |response|
        raise ActiveRecord::RecordNotFound unless response&.id == @response_id.to_i && response.user_id == @owner.id

        @practice = response.finding_practices.lock.find_by(section_key: @section_key)
        @attempt = @practice && FindingPracticeAttempt.lock.find_by(finding_practice: @practice)
        raise ActiveRecord::RecordNotFound if @attempt_id && @attempt&.id != @attempt_id.to_i

        yield response
      end
    end
  end

  def capture(response, action, answer)
    return start_claim(response) if action == :start

    if action == :retry
      return current_outcome unless @attempt.retryable?
    else
      return current_outcome unless @attempt.status == "ready"
    end
    @source = @attempt.artifact.present? ? @practice.graded_source : @practice.current_source
    return outcome(:stale) unless @source

    if %w[generation_failed generating].include?(@attempt.status)
      return outcome(:stale) unless ImmediateFindingPlan.eligible?(user: @owner, source: @source, language: @attempt.language)
      return claim("generating")
    end
    return outcome(:stale) unless bound_target?(@attempt.artifact, @attempt.target)
    if action == :submit
      text = normalized_answer(answer)
      return outcome(:invalid_answer) unless text

      @attempt.answer = text
    end
    claim("grading")
  end

  def start_claim(response)
    @source = @practice ? @practice.current_source : FindingSource.for(response, @section_key)
    return outcome(:stale) unless @source && @source.finding_key == @finding_key
    return current_outcome if @attempt
    return outcome(:stale) if @practice&.status == "resolved"

    language = response.daily_exercise.language
    return outcome(:stale) unless ImmediateFindingPlan.eligible?(user: @owner, source: @source, language: language)

    @practice ||= response.finding_practices.create!(@source.to_h.slice(*FindingPractice::SOURCE_FIELDS).merge(status: "available"))
    @attempt = @practice.build_finding_practice_attempt(language: language)
    claim("generating")
  end

  def normalized_answer(answer)
    return unless answer.is_a?(String) && answer.valid_encoding? && answer.size <= FindingPracticeAttempt::MAX_ANSWER_LENGTH

    text = UserText.normalize(answer)
    text if text.present? && text.size <= FindingPracticeAttempt::MAX_ANSWER_LENGTH
  end

  def claim(stage)
    @stage = stage
    @claim = [ Time.current.floor(6), (@attempt.updated_at + Rational(1, 1_000_000) if @attempt.updated_at) ].compact.max
    @attempt.update!(status: stage, claimed_at: @claim)
    @attempt_id = @attempt.id
    if stage == "generating"
      @routing = PracticeGeneration::ProviderState.capture(@owner)
      @rung = kind_settings
    else
      @routing = grade_route
      @frozen_input = @attempt.attributes.slice("artifact", "target", "answer").deep_dup
    end
    nil
  end

  def perform
    payload = if @stage == "generating"
      AiService.for(@owner).generate_judged_exercise(@owner, language: @attempt.language, finding_source: @source, immediate: true,
        deadline: GenerationDeadline.new(@claim + ImmediateFindingPlan.generation_budget))
    else
      AiService.for(@owner).grade_immediate_finding(@owner, @attempt, claim: @claim)
    end
    store(payload)
  rescue ProviderError, SetupError => error
    store(nil, error: error)
  rescue ImmediateFindingPlan::Ineligible
    store(nil)
  rescue StandardError
    store(nil)
    raise
  end

  def store(payload, error: nil)
    User.uncached { with_locked_source { finish(payload, error) } }
  rescue ActiveRecord::RecordNotFound
    Outcome.new(:stale, nil, nil)
  end

  def finish(payload, error)
    return current_outcome unless @attempt.status == @stage && @attempt.claimed_at == @claim

    if !@attempt.retryable? && (@stage == "grading" ? @practice.graded_source : @practice.current_source) == @source
      fields = verified_fields(payload) if payload
      failure = error if error && current_route?
    end
    @attempt.update!(**(fields || { status: FindingPracticeAttempt::FAILURES.fetch(@stage) }), claimed_at: nil, updated_at: [ Time.current, @claim ].max)
    current_outcome.with(error: failure)
  end

  def current_route? = @stage == "grading" ? grade_route == @routing : @routing.current?(@owner)

  def verified_fields(payload)
    if @stage == "grading"
      return unless grade_route == @routing && @attempt.attributes.slice("artifact", "target", "answer") == @frozen_input
      return { result: payload, status: "completed" }
    end

    return unless @routing.validates_result?(@owner, payload) && kind_settings == @rung
    return unless ImmediateFindingPlan.eligible?(user: @owner, source: @source, language: @attempt.language)
    return unless payload.problem_set.keys == [ @section_key ] && payload.dropped_sections.empty?

    section = payload.problem_set.fetch(@section_key)
    return unless bound_target?(section, payload.finding_target) && section["pitched_at"] == @rung.first

    { artifact: section, target: payload.finding_target, status: "ready" }
  end

  def bound_target?(section, target)
    FindingTargetGrade.criterion_for_artifact(source: @source, target: target, data: section).present?
  end

  def kind_settings = [ @owner.kind_rungs.fetch(@section_key), KindDifficulty.for(@owner).locked?(ExerciseSection.for(@section_key)) ]

  def grade_route
    preferences = AiModelPreferences.for(@owner)
    target = preferences&.target_for(:grading)
    [ preferences.present?, target, @owner.provider_credential_identity(target&.fetch("provider") || @owner.provider) ]
  end

  def current_outcome = outcome(FindingPracticeAttempt::FAILURES.key?(@attempt.status) ? :busy : @attempt.status.to_sym)
  def outcome(status) = Outcome.new(status, @attempt, nil)
end
