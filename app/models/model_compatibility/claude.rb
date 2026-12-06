class ModelCompatibility::Claude < ModelCompatibility::Policy
  private

  def supports_endpoint? = true

  def text?
    return super if @public["output_modalities"].present?

    @native.key?("structured_outputs")
  end

  def supports_schema? = @native["structured_outputs"] == true

  def controls_for(responsibility, capped:)
    effort_levels = Array(@native["effort_levels"])
    unless capped
      effort = (%w[medium low high] & effort_levels).first
      return effort ? { "effort" => effort } : {}
    end

    modes = @native.fetch("thinking_modes", {})
    if responsibility == "judging" && (approved = @adapter.approved_explicit_prose_controls(@native.fetch("id"))) &&
        modes[approved.dig("thinking", "type")] == true && effort_levels.include?(approved["effort"])
      return approved
    end

    thinking = %w[disabled between_tools].find { |type| modes[type] == true }
    { "thinking" => { "type" => thinking } } if thinking
  end
end
