class FindingPracticeAction
  TARGET = { "schedule" => "scheduled", "dismiss" => "dismissed", "defer" => "deferred", "cancel" => "cancelled" }.freeze
  FROM = { "schedule" => [ nil, "available", "dismissed", "deferred", "cancelled" ],
    "dismiss" => [ nil, "available" ], "defer" => [ "scheduled" ], "cancel" => [ "scheduled" ] }.freeze

  def initialize(user:, response_id:, input:)
    @user_id, @response_id, @input = user.id, response_id, input
    @intent = input[:intent]
    @section = input[:section_key]
  end

  def call
    User.transaction do
      @owner = User.active.lock.find(@user_id)
      source = @owner.daily_responses.find(@response_id)
      @owner.daily_exercises.find(source.daily_exercise_id).with_response_locked do |response|
        raise ActiveRecord::RecordNotFound unless response&.id == source.id && response.user_id == @owner.id

        apply(response)
      end
    end
  end

  private

  def apply(response)
    return :invalid unless TARGET.key?(@intent) && @input[:expected_state].present?
    return :invalid if replacing? && @intent != "schedule"

    @row = response.finding_practices.lock.find_by(section_key: @section)
    return :stale if @row && @row.finding_key != @input[:finding_key]
    return TARGET.fetch(@intent).to_sym if @row && @row.status == TARGET.fetch(@intent)
    return :stale unless @input[:expected_state] == FindingPractice.state_token(@row) && FROM.fetch(@intent).include?(@row&.status)

    if @row.nil? || @intent == "schedule"
      source = @row ? @row.current_source : FindingSource.for(response, @section)
      return :stale unless source && source.finding_key == @input[:finding_key]

      @row ||= response.finding_practices.build(source.to_h.slice(*FindingPractice::SOURCE_FIELDS))
    end
    return schedule if @intent == "schedule"

    @row.update!(status: TARGET.fetch(@intent))
    @row.status.to_sym
  end

  def replacing? = @input[:replace_id].present? || @input[:replace_state].present?

  def schedule
    active = @owner.finding_practices.scheduled.to_a
    if replacing?
      prior = active.find { |row| row.id.to_s == @input[:replace_id].to_s }
      return :stale unless active.size == FindingPractice::SCHEDULE_LIMIT && prior && FindingPractice.state_token(prior) == @input[:replace_state]

      prior.update!(status: "deferred")
    elsif active.size >= FindingPractice::SCHEDULE_LIMIT
      return :full
    end

    @row.accept_for_practice!
    :scheduled
  end
end
