class DashboardController < ApplicationController
  include LearnerNotesGate
  include LearnerNoteQuestions
  include CurrentSetLookup

  FRESHNESS_CHECK_GAP = 60.seconds
  REPLACED_NOTICE_SHOWN_FOR = 10.seconds

  FRESHNESS_REPLIES = {
    current:  { stale: false, replaced: false },
    stale:    { stale: true, replaced: false },
    replaced: { stale: true, replaced: true },
    out_of_date: { stale: false, replaced: false, out_of_date: true }
  }.freeze

  # no-store, or Back after submit → review replays the cached empty form with a Submit button that re-posts it.
  before_action :no_store, only: :show

  def show
    return redirect_to(welcome_path) if current_user.first_run?

    load_todays_set
    @stale_set_banner = StaleSetBanner.enabled?
    @automatic_pause = current_user.generation_paused_automatically?
    load_submitted_day_details
    @daily_kind_pickers = DailyKindSwap::Picker.for_day(current_user, exercise: @exercise, response: @response)

    return @content_state = :generating if @exercise&.regenerating?

    @exercise&.mark_opened!
    load_learner_note_boxes if @response&.submitted? && learner_notes_on?
    @regeneration_failed = @exercise.present? && current_user.generation_failed_today?
    @content_state = settle_missing_set if @exercise.nil?
  end

  # GET /dashboard/status — polled by dashboard/_generating.
  def status
    exercise = waited_on_set || current_user.todays_exercise

    if exercise&.regenerating?
      render json: { status: "pending" }
    elsif exercise
      render json: { status: "ready" }
    elsif current_user.generation_failed_today?
      render json: { status: "failed", message: current_user.generation_failure_message(surface: :generation) }
    else
      render json: { status: "pending" }
    end
  end

  # GET /dashboard/freshness
  def freshness
    exercise = current_user.current_exercise(held: HeldSetLookup.enabled?)
    outcome = exercise&.freshness_against(params[:shown]) || :current
    outcome = :out_of_date if StaleSetBanner.enabled? && exercise.nil? && params[:shown].present?

    render json: freshness_reply(outcome)
  end

  private

  def waited_on_set
    params[:set].presence && current_user.daily_exercises.find_by(id: params[:set])
  end

  def freshness_reply(outcome)
    reply = FRESHNESS_REPLIES.fetch(outcome)
    return reply unless StaleSetBanner.enabled? && outcome != :current

    banner = outcome == :out_of_date ? out_of_date_sentence(params[:shown]) : t(StaleSetNotice.newer_set(outcome))
    reply.merge(banner: banner)
  end

  def load_todays_set
    @exercise = current_user.current_exercise!(carry: true)
    @exercise = nil if @exercise && handed_out_over?(@exercise)
    @response = @exercise&.daily_response&.tap { |stored| stored.user = current_user } ||
                @exercise && DailyResponse.new(user: current_user, daily_exercise: @exercise, date: @exercise.date)
  end

  def handed_out_over?(exercise)
    return false unless exercise.dated_before_today?

    state = todays_missing_set_state
    state == :generating || (state == :start_generation && ScheduledGeneration.due?(current_user))
  end

  def todays_missing_set_state
    @todays_missing_set_state ||= missing_set_state(manual_trigger: flash[:generating].present?)
  end

  def load_submitted_day_details
    return unless @response&.submitted?

    if current_user.suggests_level_moves?
      evidence = LevelSuggestion::Evidence.for(current_user)
      @level_suggestion = LevelSuggestion.for(current_user, evidence: evidence)
      @level_suggestion_breadth = LevelSuggestion.breadth(proposal: @level_suggestion, results: evidence.results,
        cutoffs: current_user.level_suggestion_cutoffs) if @level_suggestion
    end
    if @response.reviewed?
      ActiveRecord::Associations::Preloader.new(records: [ @response ], associations: [ :review_objections, :latest_section_rating_revisions, { finding_practices: :finding_practice_attempt } ]).call
    end
  end

  def load_learner_note_boxes
    note = @exercise.learner_note
    if note&.body.present?
      @note_box = { question: NoteQuestion.saved_text(note.question_key), body: note.body }
    end
    @explain_box = explain_box_for(@exercise, learner_day(@exercise, @response), note)
  end

  def settle_missing_set
    state = todays_missing_set_state
    return state unless state == :start_generation

    GenerateDailyExercisesJob.perform_later(user_id: current_user.id)
    :generating
  end
end
