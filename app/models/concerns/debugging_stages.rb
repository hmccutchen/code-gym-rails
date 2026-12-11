# Design notes: docs/code-notes/app/models/concerns/debugging_stages.md
module DebuggingStages
  extend ActiveSupport::Concern

  def frozen_debugging_stages(section)
    return [] unless has_attribute?(:debugging_stages) && debugging_stages.is_a?(Hash)

    stages = debugging_stages[section.to_s]
    return [] unless stages.is_a?(Array)

    stages.take_while { |stage| stage.is_a?(Hash) && stage["answer"].is_a?(String) && stage["frozen_at"].is_a?(String) }
  end

  def frozen_debugging_stage_count(section) = frozen_debugging_stages(section).size

  def debugging_stage_frozen?
    has_attribute?(:debugging_stages) && debugging_stages.is_a?(Hash) && debugging_stages.keys.any? { |section| frozen_debugging_stage_count(section).positive? }
  end

  def with_frozen_stages(section, data) = ExerciseSection.for(section).with_frozen_stages(data, frozen_debugging_stages(section))

  def open_debugging_stage(section)
    ExerciseSection::Debugging::Stages.open_stage(daily_exercise&.problem_set&.dig(section.to_s), frozen_debugging_stage_count(section))
  end

  def stage_shown?(section, posted_stage) = submitted? || (posted_stage.presence || 1).to_i == open_debugging_stage(section)

  def freeze_open_stages_on_submit
    section_keys.each do |section|
      next unless ExerciseSection.for(section).stage_count(daily_exercise.problem_set[section]) > 1

      append_frozen_stage(section, answers[section].to_s)
    end
  end

  # Under DailyExercise#with_response_locked: a repeat of the stage just frozen gets the same reveal.
  def freeze_debugging_stage!(section, stage:, answer:, shown_scope:)
    daily_exercise.with_response_locked do |locked|
      next :stale unless locked&.id == id && daily_exercise.draft_scope == shown_scope.to_s
      next :submitted if locked.submitted?

      locked.freeze_open_stage(section.to_s, stage.to_i, answer)
    end
  end

  protected

  def freeze_open_stage(section, stage, answer)
    total = ExerciseSection.for(section).stage_count(daily_exercise.problem_set[section])
    frozen = frozen_debugging_stage_count(section)
    return :not_staged unless section_keys.include?(section) && total > 1
    return :repeated if stage == frozen && stage.positive?
    return :stage_mismatch unless stage == frozen + 1
    return :last_stage if stage >= total

    text = DailyResponse.normalize_answers({ section => answer.to_s }, daily_exercise)[section].to_s
    return :blank if text.strip.empty?

    append_frozen_stage(section, text)
    save!
    :revealed
  end

  private

  def append_frozen_stage(section, text)
    stages = debugging_stages.is_a?(Hash) ? debugging_stages.deep_dup : {}
    stages[section] = frozen_debugging_stages(section) + [ { "answer" => text, "frozen_at" => Time.current.iso8601 } ]
    self.debugging_stages = stages
    self.answers = answers.merge(section => "")
  end
end
