class ResponsesController < ApplicationController
  include ProviderFailureRendering
  include CurrentSetLookup

  before_action :set_response, only: [ :review, :review_status, :email_review, :explain_differently, :follow_ups, :start_over ]
  before_action :require_reviewed_section!, only: [ :explain_differently, :follow_ups ]

  MAX_DUCK_TURNS_PER_SECTION = 6

  MAX_DUCK_MESSAGE_LENGTH = 2_000

  DUCK_REPLY_BYTES_PER_TOKEN = 4
  DUCK_ASSISTANT_REPLY_BYTE_ALLOWANCE = CallProfiles::DUCK_RESPONSE_MAX_TOKENS * DUCK_REPLY_BYTES_PER_TOKEN
  MAX_DUCK_THREAD_BYTES = MAX_DUCK_TURNS_PER_SECTION *
    (MAX_DUCK_MESSAGE_LENGTH * 4 + DUCK_ASSISTANT_REPLY_BYTE_ALLOWANCE)

  def create
    exercise = current_set
    return reply_set_not_current unless exercise

    ExerciseAdditionLifecycle.recover!(exercise) if submitting?
    outcome = save_answers_under_lock(exercise)
    return redirect_to(login_path, alert: t("flash.application.login_required")) if outcome == :deleted
    return render_stale_answers(**stale_set_banner(exercise)) if outcome == :stale
    return render_addition_conflict(outcome, exercise) if %i[addition_busy manifest_changed].include?(outcome)

    if outcome == :newly_submitted
      GenerateConceptReferenceJob.queue_missing(current_user, exercise.concept_pairs)
      ExtractLearnerItemsJob.queue_for_submitted(current_user, exercise)
    end
    render_save_result(outcome != :failed)
  end

  # POST /responses/readiness
  def readiness
    exercise = current_user.current_exercise
    return render_set_not_current unless exercise

    state = readiness_under_lock(exercise)
    return render_set_not_current if state == :not_current
    return render_stale_answers(**stale_set_banner(exercise)) if state == :stale
    return render_addition_conflict(state, exercise) if state == :manifest_changed

    render json: state
  rescue ActiveRecord::RecordNotFound
    render_set_not_current
  end

  # POST /responses/:id/review
  def review
    outcome = ResponseReview.new(@response, user: current_user).call

    case outcome.status
    when :not_submitted    then redirect_to root_path, alert: t("flash.responses.not_submitted")
    when :already_reviewed then redirect_to review_anchor, notice: t("flash.responses.already_reviewed")
    when :busy             then redirect_to root_path, alert: t("flash.responses.review_already_running")
    when :set_cleared      then redirect_to root_path, alert: t("flash.responses.set_cleared_during_review")
    when :provider_error   then redirect_to_review_failure(provider_failure_text(outcome.error, :review))
    when :ready            then redirect_to review_anchor, notice: t("flash.responses.review_ready")
    when :partial          then redirect_to review_anchor, notice: partial_review_notice(outcome)
    when :failed           then redirect_to_review_failure(review_failure_text(outcome.failures, :review))
    else raise ArgumentError, "Unhandled review outcome: #{outcome.status.inspect}"
    end
  end

  # GET /responses/:id/review_status
  def review_status
    render json: { status: @response.reviewing? ? "pending" : "ready" }
  end

  # DELETE /responses/:id/start_over
  def start_over
    carry_held_set_forward_if_named
    ExerciseAdditionLifecycle.recover!(@response.daily_exercise)
    outcome = @response.daily_exercise.start_over!(response_id: @response.id)
    case outcome
    when :reviewed then redirect_to root_path, alert: t("flash.responses.start_over_after_review")
    when :not_current then redirect_to root_path, alert: t("flash.responses.start_over_not_current")
    when :reviewing then redirect_to root_path, alert: t("flash.responses.start_over_while_reviewing")
    when :addition_busy then redirect_to root_path, alert: t("flash.responses.start_over_while_adding")
    when :stages_frozen then redirect_to root_path, alert: t("flash.responses.start_over_after_stage")
    when :stale then render_stale_answers(t("flash.responses.start_over_stale"))
    when :cleared then redirect_to root_path, notice: t("flash.responses.answers_cleared")
    else raise ArgumentError, "Unhandled start-over outcome: #{outcome.inspect}"
    end
  rescue ActiveRecord::RecordInvalid => error
    Rails.logger.warn("[start_over] user=#{current_user.id} refused=#{error.record.class} on=#{error.record.errors.attribute_names.join(",")}")
    redirect_to root_path, alert: t("flash.responses.start_over_failed")
  end

  # POST /responses/:id/email_review
  def email_review
    return redirect_to root_path, alert: t("flash.responses.no_review_to_email") unless @response.fully_reviewed?

    ReviewMailer.send_review(@response).deliver_later
    redirect_to root_path, notice: t("flash.responses.review_emailed", email: current_user.email)
  end

  # POST /responses/:id/explain_differently
  def explain_differently
    return render_section_error(alternates_used_message) unless @response.alternates_left(@section).positive?

    alternate = AiService.for(current_user).explain_differently(
      current_user, @response.daily_exercise, @response,
      section: @section, prior_alternates: Array(@response.review_alternates[@section])
    )

    capped_outcome(@response.append_alternate!(@section, alternate), alternates_used_message) do |remaining|
      { alternate: alternate, alternate_html: helpers.glossary_wrap(alternate).to_str, remaining: remaining }
    end
  rescue ProviderError, SetupError => e
    render_provider_failure(e, :alternate)
  end

  # POST /responses/:id/follow_ups
  def follow_ups
    question = UserText.clean(params[:question], limit: UserText::MAX_QUESTION_LENGTH).strip
    return render_section_error(t("errors.responses.question_blank")) if question.blank?

    return render_section_error(follow_ups_used_message) unless @response.follow_ups_left(@section).positive?

    thread = @response.follow_up_turns(@section).map { |turn| { role: turn.role, content: turn.content } }

    answer = AiService.for(current_user).answer_follow_up(
      current_user, @response.daily_exercise, @response,
      section: @section, question: question, thread: thread
    )

    outcome = @response.append_follow_up!(@section, question: question, answer: answer)
    capped_outcome(outcome, follow_ups_used_message) do |remaining|
      { question: question, answer: answer, remaining: remaining }
    end
  rescue ProviderError, SetupError => e
    render_provider_failure(e, :follow_up)
  end

  # POST /responses/duck_thread
  def duck_thread
    exercise, section, message = load_duck_turn
    return unless exercise
    store = DuckThread.for(exercise)
    return duck_outcome(:stale) if stale_page_scope?(exercise) || params[:version].to_i != store.version_for(section)

    refusal = stored_thread_refusal(store, section)
    return render_section_error(refusal) if refusal

    answer = DuckAnswer.ask(current_user, exercise, section: section, message: message, store: store)
    outcome = DuckThread.append!(exercise, section, message: message, answer: answer.text, point: answer.point,
                                 expected_version: store.version_for(section), expected_scope: params[:draft_scope].to_s)
    answer.log_stored if DuckThread.stored?(outcome)
    duck_outcome(outcome) { |version| { answer: answer.text, version: version } }
  rescue ProviderError, SetupError => e
    render_provider_failure(e, :duck)
  end

  # DELETE /responses/duck_thread
  def clear_duck_thread
    exercise, section = load_duck_section
    return unless exercise
    return duck_outcome(:stale) if stale_page_scope?(exercise)

    outcome = DuckThread.clear!(exercise, section, expected_scope: params[:draft_scope].to_s)
    duck_outcome(outcome) { |version| { version: version } }
  end

  # POST /responses/pseudocode_critique
  def pseudocode_critique
    return unless (context = load_pseudocode_context)

    row, section, pseudocode = context
    token, refusal = row.claim_pseudocode_critique!(section, shown_scope: params[:draft_scope])
    return stale_page_refusal(row.daily_exercise) if refusal == :stale
    return render_section_error(t("errors.responses.pseudocode.#{refusal}")) if refusal

    result = AiService.for(current_user).critique_pseudocode(
      current_user, row.daily_exercise, section: section, pseudocode: pseudocode
    )
    row.record_pseudocode_critique!(section, token, pseudocode: pseudocode, gaps_found: result[:gaps_found], gaps: result[:gaps])

    render json: { status: "ok", gaps_found: result[:gaps_found], gaps: result[:gaps] }
  rescue ProviderError, SetupError => e
    row.release_pseudocode_critique!(section, token) if token
    render_provider_failure(e, :critique)
  end

  # POST /responses/debugging_stage
  def debugging_stage
    exercise = current_set
    return not_current_refusal unless exercise
    return stale_page_refusal(exercise) if stale_page_scope?(exercise)

    section = params[:section].to_s
    return render_section_error(t("errors.section_not_in_exercise")) unless exercise.active_section_keys.include?(section)

    stage, answer = debugging_stage_params(section)
    return render_section_error(t("errors.responses.debugging_stage.invalid")) unless stage

    row = persisted_response_for(exercise)
    outcome = row.freeze_debugging_stage!(section, stage: stage, answer: answer, shown_scope: params[:draft_scope])
    render_debugging_stage(outcome, exercise, row, section)
  end

  private

  def redirect_to_review_failure(text)
    redirect_to root_path, flash: { alert: text.full, **model_settings_repair(text) }
  end

  def debugging_stage_params(section)
    stage, answers = params[:stage], params[:answers]
    return unless stage.is_a?(Integer) || (stage.is_a?(String) && stage.match?(/\A\d+\z/))
    return unless answers.is_a?(ActionController::Parameters) && answers[section].is_a?(String)

    [ stage.to_i, answers[section] ]
  end

  def render_debugging_stage(outcome, exercise, row, section)
    case outcome.status
    when :revealed, :repeated then render json: { status: "ok", **revealed_stage(outcome, exercise, row, section) }
    when :stale, :stage_mismatch then render_stale_answers(**stale_set_banner(exercise))
    when :blank, :last_stage, :not_staged, :submitted then render_section_error(t("errors.responses.debugging_stage.#{outcome.status}"))
    else raise ArgumentError, "unhandled debugging stage outcome: #{outcome.status.inspect}"
    end
  end

  def revealed_stage(outcome, exercise, row, section)
    shown = ExerciseSection.for(section).visible(exercise.problem_set[section], through: outcome.open_stage)
    frozen = outcome.frozen_stage
    { stage: outcome.open_stage, final: outcome.open_stage == outcome.total,
      draft: helpers.answer_starting_value(row, section, outcome.open_draft, outcome.open_section).to_s,
      frozen_html: render_to_string(partial: "responses/answers/debugging_frozen_stage", formats: [ :html ],
                                    locals: { section: shown, stage: frozen["number"], total: outcome.total, answer: frozen["answer"] }),
      stage_html: render_to_string(partial: "responses/answers/debugging_stage", formats: [ :html ],
                                   locals: { section: shown, stage: outcome.open_stage, total: outcome.total }) }
  end

  def stale_answer_sections(exercise)
    submitted = response_params[:answers]&.slice(*exercise.active_section_keys)
    return [] if submitted.blank?

    submitted.keys.map(&:to_s) - DailyResponse.normalize_answers(submitted, exercise).keys.map(&:to_s)
  end

  def stale_stage?(locked)
    return false unless locked

    stages = response_params[:stages].to_h
    (response_params[:answers]&.keys || []).any? { |key| !locked.stage_shown?(key.to_s, stages[key]) }
  end

  def stale_draft_scope?(exercise)
    posted = response_params[:draft_scope]
    posted.present? && posted != exercise.draft_scope
  end

  def readiness_under_lock(exercise)
    exercise.with_response_locked do |locked|
      next :not_current unless current_user.reload.current_exercise&.id == exercise.id
      next :stale unless response_params[:draft_scope].to_s == exercise.draft_scope
      next :manifest_changed unless response_params[:manifest_revision].to_s == exercise.manifest_revision.to_s

      @response = locked || exercise.build_daily_response(user: current_user, date: exercise.date)
      { **submit_state, submitted: @response.submitted?, draft_token: @response.draft_token,
        matches_draft: complete_readiness_payload? && @response.matches_visible_draft?(response_params[:answers].to_h, response_params[:section_ratings].to_h) }
    end
  end

  def complete_readiness_payload?
    %i[answers section_ratings].all? do |field|
      original = params.require(:response)[field]
      permitted = response_params[field]
      original.is_a?(ActionController::Parameters) && permitted.is_a?(ActionController::Parameters) && original.keys.sort == permitted.keys.sort
    end
  end

  def save_answers_under_lock(exercise)
    exercise.with_response_locked do |locked|
      next :stale if stale_draft_scope?(exercise) || stale_answer_sections(exercise).any? || stale_stage?(locked)
      refusal = submission_refusal(exercise, locked)
      next refusal if refusal

      @response = locked || persisted_response_for(exercise).lock!
      newly_submitted = false
      unless @response.submitted?
        assign_draft_response(exercise)
        newly_submitted = @response.submitted?
      end
      raise ActiveRecord::Rollback if newly_submitted && refuse_unsubmittable
      next :failed unless @response.save

      newly_submitted ? :newly_submitted : :saved
    end || :failed
  rescue ActiveRecord::RecordNotFound
    raise if User.exists?(current_user.id)

    :deleted
  end

  def submitting? = response_params[:submit] == "1"

  def submission_refusal(exercise, response)
    return unless submitting? && !response&.submitted?
    return :stale unless response_params[:draft_scope].to_s == exercise.draft_scope
    return :addition_busy if exercise.addition_pending?
    :manifest_changed unless response_params[:manifest_revision].to_s == exercise.manifest_revision.to_s
  end

  def render_addition_conflict(outcome, exercise)
    message = t("errors.responses.#{outcome}")
    respond_to do |format|
      format.json { render_json_error(message, status: :conflict, outcome: outcome.to_s, **manifest_state(exercise)) }
      format.html { redirect_to root_path, alert: message }
    end
  end

  def manifest_state(exercise)
    { draft_scope: exercise.draft_scope, manifest_revision: exercise.manifest_revision }
  end

  def refuse_unsubmittable
    blocker = @response.submit_blocker
    @response.errors.add(:base, t("dashboard.exercise.submit_nudges.#{blocker}")) if blocker
    blocker
  end

  def reply_set_not_current
    respond_to do |format|
      format.json { render_set_not_current }
      format.html { redirect_to root_path, alert: t("errors.set_not_current") }
    end
  end

  def render_stale_answers(message = t("flash.responses.stale_answers"), **banner)
    respond_to do |format|
      format.json do
        render_json_error(message, status: :conflict, outcome: "stale", **banner)
      end
      format.html { redirect_to root_path, alert: message }
    end
  end

  def assign_draft_response(exercise)
    submitted_answers = response_params[:answers]&.slice(*exercise.active_section_keys)
    submitted_answers = DailyResponse.normalize_answers(submitted_answers, exercise) if submitted_answers
    @response.assign_attributes(
      answers: @response.answers.merge(submitted_answers || {}).slice(*exercise.active_section_keys),
      submitted_at: response_params[:submit] == "1" ? Time.current : nil,
      concept_tags: exercise_concept_tags(exercise)
    )
    @response.assign_draft_ratings(response_params[:section_ratings]&.to_h)
    @response.merge_draft_aids(response_params[:aids]&.to_h)
    if response_params[:submit] == "1"
      @response.freeze_open_stages_on_submit
      @response.record_aids_on_submit(exercise.duck_use_by_section)
      @response.section_ratings = @response.section_ratings.slice(*@response.answered_sections)
    end
  end

  def submit_state
    { **manifest_state(@response.daily_exercise), answered_sections: @response.answered_sections, submit_blocker: @response.submit_blocker,
      section_statuses: @response.section_keys.index_with { |key| helpers.section_status(@response, key) } }
  end

  def render_save_result(saved)
    respond_to do |format|
      format.json do
        if saved
          payload = { status: "saved", completeness: @response.completeness, submitted: @response.submitted?,
                      draft_token: @response.draft_token, **submit_state }
          payload[:review_url] = review_response_path(@response) if response_params[:submit] == "1"
          render json: payload
        else
          render_json_error(@response.errors.full_messages.to_sentence, status: :unprocessable_content, **submit_state)
        end
      end
      format.html do
        if saved
          redirect_to root_path
        else
          redirect_to root_path, alert: t("flash.responses.save_failed")
        end
      end
    end
  end

  def load_duck_section
    exercise = current_set
    return not_current_refusal unless exercise

    section = params[:section].to_s
    return duck_refusal(t("errors.section_not_in_exercise")) unless exercise.active_section_keys.include?(section)

    existing = current_user.daily_responses.find_by(daily_exercise: exercise)
    return duck_refusal(t("errors.responses.duck_after_submit")) if existing&.submitted?

    [ exercise, section ]
  end

  def load_duck_turn
    exercise, section = load_duck_section
    return unless exercise

    message = UserText.normalize(params[:message]).strip
    return duck_refusal(t("errors.responses.message_blank")) if message.blank?
    if message.length > MAX_DUCK_MESSAGE_LENGTH
      return duck_refusal(t("errors.responses.message_too_long", max: MAX_DUCK_MESSAGE_LENGTH))
    end

    [ exercise, section, message ]
  end

  def stored_thread_refusal(store, section)
    if store.byte_size(section) > MAX_DUCK_THREAD_BYTES
      t("errors.responses.conversation_too_long")
    elsif store.user_turn_count(section) >= MAX_DUCK_TURNS_PER_SECTION
      t("duck.turns_used", count: MAX_DUCK_TURNS_PER_SECTION)
    end
  end

  def capped_outcome(outcome, capped_message)
    case outcome
    when Integer then render json: { status: "ok", **yield(outcome) }
    when :capped then render_section_error(capped_message)
    else raise ArgumentError, "unhandled append outcome: #{outcome.inspect}"
    end
  end

  def alternates_used_message
    t("errors.responses.alternates_used", count: DailyResponse::MAX_ALTERNATES_PER_SECTION)
  end

  def follow_ups_used_message
    t("review.follow_ups_used", count: DailyResponse::MAX_FOLLOW_UPS_PER_SECTION)
  end

  def stale_page_scope?(exercise) = params[:draft_scope].to_s != exercise.draft_scope

  # Anything not stored or :submitted is :stale or :deleted: a moved version, a regenerated set or a deleted account.
  def duck_outcome(outcome)
    if DuckThread.stored?(outcome) then render json: { status: "ok", **yield(outcome) }
    elsif outcome == :submitted then render_section_error(t("errors.responses.duck_after_submit"))
    else render_json_error(t("flash.responses.stale_answers"), status: :conflict)
    end
  end

  def not_current_refusal
    render_set_not_current
    nil
  end

  def duck_refusal(message, status: :unprocessable_content)
    render_json_error(message, status: status)
    nil
  end

  def load_pseudocode_context
    exercise = current_set
    return not_current_refusal unless exercise
    return stale_page_refusal(exercise) if stale_page_scope?(exercise)

    section = ExerciseSection::PseudocodeToCode.key
    return pseudocode_error(t("errors.responses.pseudocode.no_section")) unless exercise.active_section_keys.include?(section)

    pseudocode = validated_pseudocode or return
    row        = open_response_for(exercise) or return

    [ row, section, pseudocode ]
  end

  def validated_pseudocode
    value = UserText.normalize(params[:pseudocode]).strip
    return pseudocode_error(t("errors.responses.pseudocode.blank")) if value.blank?
    if value.length > ExerciseSection::PseudocodeToCode::MAX_PSEUDOCODE_LENGTH
      return pseudocode_error(t("errors.responses.pseudocode.too_long", max: ExerciseSection::PseudocodeToCode::MAX_PSEUDOCODE_LENGTH))
    end

    value
  end

  def open_response_for(exercise)
    row = persisted_response_for(exercise)
    return pseudocode_error(t("errors.responses.pseudocode.after_submit")) if row.submitted?

    row
  end

  def persisted_response_for(exercise)
    ActiveRecord::Base.transaction(requires_new: true) do
      current_user.daily_responses.find_or_create_by!(daily_exercise: exercise, date: exercise.date)
    end
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    current_user.daily_responses.find_by!(date: exercise.date)
  end

  def stale_page_refusal(exercise)
    render_stale_answers(**stale_set_banner(exercise))
    nil
  end

  def pseudocode_error(message)
    render_section_error(message)
    nil
  end

  def review_anchor
    root_path(anchor: "ai-review")
  end

  def set_response
    @response = current_user.daily_responses.find(params[:id])
  end

  def carry_held_set_forward_if_named
    current_user.carry_held_set_forward!(only: @response.daily_exercise_id) if HeldSetLookup.enabled?
  end

  def require_reviewed_section!
    @section = params[:section].to_s
    return render_section_error(t("errors.section_not_in_exercise")) unless @response.daily_exercise.problem_set.key?(@section)
    render_section_error(t("errors.responses.no_review_yet")) unless @response.section_reviewed?(@section)
  end

  def render_section_error(message)
    render_json_error(message, status: :unprocessable_content)
  end

  def partial_review_notice(outcome)
    t("flash.responses.review_partial", reviewed: outcome.successes.size, total: outcome.missing.size,
                                        reason: review_failure_text(outcome.failures, :review_partial).brief)
  end

  def review_failure_text(failures, surface)
    kind    = failures.values.map { |f| f[:failure] }.tally.max_by { |_, count| count }.first
    example = failures.values.find { |f| f[:failure] == kind }
    ProviderFailureText.new(kind, provider: example[:provider] || current_user.provider, surface: surface,
                            failed_at: example[:failed_at] || Time.current, zone: current_user.effective_time_zone,
                            retry_after: example[:retry_after])
  end

  def response_params
    @response_params ||= params.require(:response).permit(
      :submit,
      :draft_scope,
      :manifest_revision,
      answers: ExerciseSection.keys,
      section_ratings: ExerciseSection.keys,
      stages: ExerciseSection.keys,
      aids: ExerciseSection.keys.index_with { [] }
    )
  end

  def exercise_concept_tags(exercise)
    exercise.active_section_keys
      .index_with { |section| exercise.problem_set.dig(section, "concept") }
      .compact
  end
end
