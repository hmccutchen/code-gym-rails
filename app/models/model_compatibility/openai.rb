class ModelCompatibility::Openai < ModelCompatibility::Policy
  private

  def controls_for(_responsibility, capped:)
    return {} if @public["reasoning"] == false

    accepted = capped ? %w[none] : %w[low minimal none]
    effort = (accepted & reasoning_levels).first
    { "effort" => effort } if effort
  end

  def lifecycle
    state = super
    return state unless @native["shutdown_at"]

    state.merge("retires_on" => @native.fetch("shutdown_at"), "deprecated" => true)
  end
end
