# Design notes: docs/code-notes/app/models/concerns/debugging_stages.md
module DebuggingStages
  extend ActiveSupport::Concern

  Freeze = Data.define(:status, :frozen_stage, :open_stage, :total, :open_draft, :open_section) do
    def self.refused(status) = new(status: status, frozen_stage: nil, open_stage: nil, total: nil, open_draft: nil, open_section: nil)
  end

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

  def section_with_stages(section, stored = section_data(section))
    (ExerciseSection.find(section) || ExerciseSection).with_frozen_stages(stored, frozen_debugging_stages(section))
  end

  def open_debugging_stage(section)
    (ExerciseSection.find(section) || ExerciseSection).open_stage(section_data(section), frozen_debugging_stage_count(section))
  end

  def stage_shown?(section, posted_stage) = submitted? || (posted_stage.presence || 1).to_i == open_debugging_stage(section)

  def freeze_open_stages_on_submit
    section_keys.each do |section|
      next unless ExerciseSection.for(section).staged?(daily_exercise.problem_set[section])

      append_frozen_stage(section, answers[section].to_s)
    end
  end

  # Under DailyExercise#with_response_locked: a repeat of the stage just frozen gets the same reveal.
  def freeze_debugging_stage!(section, stage:, answer:, shown_scope:)
    daily_exercise.with_response_locked do |locked|
      next Freeze.refused(:stale) unless locked&.id == id && daily_exercise.draft_scope == shown_scope.to_s
      next Freeze.refused(:submitted) if locked.submitted?

      locked.freeze_open_stage(section.to_s, stage.to_i, answer)
    end
  end

  protected

  def freeze_open_stage(section, stage, answer)
    kind = ExerciseSection.for(section)
    total = kind.stage_count(daily_exercise.problem_set[section])
    frozen = frozen_debugging_stage_count(section)
    return Freeze.refused(:not_staged) unless section_keys.include?(section) && kind.staged?(daily_exercise.problem_set[section])
    return frozen_outcome(:repeated, section, stage, total) if stage == frozen && stage.positive?
    return Freeze.refused(:stage_mismatch) unless stage == frozen + 1
    return Freeze.refused(:last_stage) if stage >= total

    text = DailyResponse.normalize_answers({ section => answer.to_s }, daily_exercise)[section].to_s
    return Freeze.refused(:blank) if text.strip.empty?

    append_frozen_stage(section, text)
    save!
    frozen_outcome(:revealed, section, stage, total)
  end

  private

  def frozen_outcome(status, section, stage, total)
    stored = frozen_debugging_stages(section).fetch(stage - 1)
    Freeze.new(status: status, frozen_stage: stored.merge("number" => stage), open_stage: stage + 1, total: total,
               open_draft: answers[section].to_s, open_section: section_with_stages(section))
  end

  def append_frozen_stage(section, text)
    stages = debugging_stages.is_a?(Hash) ? debugging_stages.deep_dup : {}
    stages[section] = frozen_debugging_stages(section) + [ { "answer" => text, "frozen_at" => Time.current.iso8601 } ]
    self.debugging_stages = stages
    self.answers = answers.merge(section => "")
  end
end
