class ModelCompatibility::Openai < ModelCompatibility::Policy
  JUDGE_FORMAT = "responses_json_object".freeze

  private

  def supports_schema? = @format == JUDGE_FORMAT

  def controls_for(responsibility, capped:)
    return {} if @public["reasoning"] == false

    accepted = capped ? %w[none] : %w[low minimal none]
    effort = (accepted & reasoning_levels).first
    return { "effort" => effort } if effort

    bounded_judge_controls if responsibility == "judging"
  end

  def bounded_judge_controls
    return unless reasoning_levels.include?("low")

    allowance = @adapter.judge_reasoning_allowance
    output_budget = CallProfiles::JUDGE_MAX_TOKENS + allowance
    return if output_tokens < output_budget
    return if @public["context_window"] && @public["context_window"] < MIN_INPUT_TOKENS + output_budget

    { "effort" => "low", "reasoning_allowance" => allowance }
  end

  def lifecycle
    state = super
    return state unless @native["shutdown_at"]

    state.merge("retires_on" => @native.fetch("shutdown_at"), "deprecated" => true)
  end
end
