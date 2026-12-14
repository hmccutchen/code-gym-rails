class PracticeGeneration::Addition
  include PracticeGeneration::Shared

  def self.capture(user, addition:, claim:)
    ExerciseAdditionLifecycle.with_locked(addition.daily_exercise) do |fresh, exercise, response|
      operation = exercise.exercise_additions.lock.find_by(id: addition.id)
      next unless fresh.id == user.id && eligible?(fresh, exercise, response, operation, claim)

      context = PracticeGeneration.capture(fresh, date: exercise.date, automatic: false).merge(
        requested_kind: operation.kind, requested_variant: operation.requested_variant, addition_id: operation.id, addition_claim: claim,
        exercise_id: exercise.id, draft_scope: exercise.draft_scope, manifest: exercise.active_section_keys,
        existing_bug_hunt: exercise.plan_notes["bug_hunt"],
        existing_concepts: exercise.section_concepts.filter_map(&:last))
      PracticeGeneration::Shared.freeze_context(context)
    end
  end

  def self.eligible?(user, exercise, response, addition, claim)
    addition && addition.status == "running" && addition.claimed_at == claim && !addition.expired? &&
      addition.date == exercise.date && addition.draft_scope == exercise.draft_scope &&
      ExerciseAdditionLifecycle.current?(user, exercise) && !response&.submitted? && !exercise.regenerating? &&
      user.provider_ready? && ExerciseAddition.available_choices(user, exercise).include?(addition.choice_key)
  end

  def commit(addition, claim)
    ExerciseAdditionLifecycle.with_locked(addition.daily_exercise) do |fresh, exercise, response|
      operation = exercise.exercise_additions.lock.find_by(id: addition.id)
      next outcome(:superseded, exercise) unless append_current?(fresh, exercise, response, operation, claim)

      key = operation.kind
      note = @judged.plan_notes["practice_schedule"]
      raise ArgumentError, "Generated sections do not match the requested exercise" unless @judged.problem_set.keys == [ key ] && @judged.dropped_sections.empty?

      notes = appended_notes(exercise, key, note)
      exercise.update!(problem_set: exercise.problem_set.merge(@judged.problem_set),
        section_order: exercise.active_section_keys + [ key ], plan_notes: notes)
      operation.update!(status: "succeeded", claimed_at: nil)
      record_judge_solves(exercise)
      outcome(:saved, exercise)
    end || outcome(:superseded)
  end

  private

  def delivered_requested_variant?(operation)
    return true unless operation.requested_variant

    variant = ExerciseSection.for(operation.kind).addition_variant(operation.requested_variant)
    @judged.schedule_context.equal?(@context) && variant&.delivered?(@judged.problem_set[operation.kind], plan: @judged.plan)
  end

  def append_current?(fresh, exercise, response, operation, claim)
    self.class.eligible?(fresh, exercise, response, operation, claim) &&
      fresh.id == @user.id && exercise.id == @context.fetch(:exercise_id) &&
      operation.id == @context.fetch(:addition_id) && operation.kind == @context.fetch(:requested_kind) &&
      operation.requested_variant == @context[:requested_variant] && delivered_requested_variant?(operation) &&
      claim == @context.fetch(:addition_claim) && exercise.draft_scope == @context.fetch(:draft_scope) &&
      exercise.active_section_keys == @context.fetch(:manifest) &&
      current?(fresh, active: PracticePolicyMode.active?(fresh))
  end

  def appended_notes(exercise, key, generated)
    notes = exercise.plan_notes.deep_dup
    notes["kind_rungs"] = notes.fetch("kind_rungs", {}).merge(@judged.plan_notes.fetch("kind_rungs", {}).slice(key))
    modes = DemandJudgment.modes(notes).except(key).merge(DemandJudgment.modes(@judged.plan_notes).slice(key))
    notes[DemandJudgment::MODES_FIELD] = modes unless modes.empty?
    notes.delete(DemandJudgment::MODES_FIELD) if modes.empty?
    judgments = DemandJudgment.entries(notes).except(key).merge(DemandJudgment.entries(@judged.plan_notes).slice(key))
    notes[DemandJudgment::FIELD] = judgments unless judgments.empty?
    notes.delete(DemandJudgment::FIELD) if judgments.empty?
    notes["bug_hunt"] = @judged.plan_notes["bug_hunt"] if @judged.plan_notes["bug_hunt"]
    return notes unless generated

    generated = PracticeSchedule::Note.decode(generated)
    original = exercise.practice_schedule
    combined = original.empty? ? generated.merge("selected_kinds" => exercise.active_section_keys, "assignments" => {}) : original.deep_dup
    # Translate legacy continuation through the current planner, preserving its original envelope.
    combined["version"] = 3
    combined["policy"] = 2
    combined.delete("phase")
    combined.delete("omitted_kind")
    combined["continuation"] = merged_continuation(original, generated, key, exercise.language)
    notes["practice_schedule"] = PracticeSchedule::Note.decode(combined)
    notes
  end
  def merged_continuation(original, generated, key, language)
    return generated.fetch("continuation") unless original["version"] == 3

    continuation = original.fetch("continuation").deep_dup
    %w[kind_service service].each do |field|
      incoming = generated.dig("continuation", field, language) || {}
      next unless incoming.key?(key)

      continuation[field][language] ||= {}
      continuation[field][language][key] = incoming.fetch(key)
    end
    continuation
  end
end
