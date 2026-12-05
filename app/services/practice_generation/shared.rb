module PracticeGeneration::Shared
  def self.freeze_context(value)
    case value
    when Hash then value.each { |key, entry| freeze_context(key); freeze_context(entry) }
    when Array then value.each { |entry| freeze_context(entry) }
    end
    value.freeze
  end

  def initialize(user, context, judged, provider)
    @user, @context, @judged, @provider = user, context, judged, provider
  end

  private

  def outcome(status, exercise = nil) = PracticeGeneration::Outcome.new(status: status, exercise: exercise)

  def current?(fresh, active:, replacement: false)
    return false unless @context.fetch(:user_id) == fresh.id && fresh.attributes.slice(*PracticeGeneration::SETTINGS) == @context.fetch(:settings)
    return false if active != @context.fetch(:active)
    return false unless @judged.schedule_context.equal?(@context) || (!@context.fetch(:active) && @judged.schedule_context.nil?)
    return true if replacement

    fresh.daily_exercises.maximum(:id) == @context.fetch(:latest_id) &&
      PracticeSchedule.context_for(fresh) == @context.fetch(:predecessor)
  end

  def record_judge_solves(exercise)
    return if @judged.solves.empty?

    draft_model = @provider.model_for("generate_exercise")
    JudgeSolve.transaction(requires_new: true) { JudgeSolve.record!(exercise, @judged.solves, draft_model: draft_model) }
  rescue JudgeSolve::RecordError => e
    Rails.logger.warn("[judge_solves_record_failed] user=#{exercise.user_id} exercise=#{exercise.id} reason=#{e.message}")
  end
end
