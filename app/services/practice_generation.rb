# Design notes: docs/code-notes/app/services/practice_generation.md
class PracticeGeneration
  include Shared

  Outcome = Data.define(:status, :exercise)
  SETTINGS = %w[daily_section_kinds section_kind_preferences_version skill_level section_kind_levels locked_section_kinds section_kind_weights excluded_section_kinds section_kind_variants section_kind_support_modes].freeze

  def self.capture(user, date:, replacing: nil, automatic: true)
    User.transaction do
      fresh = User.lock.find(user.id)
      active = PracticePolicyMode.active?(fresh)
      predecessor = PracticeSchedule.context_for(fresh)
      note = PracticeSchedule.context_for(fresh, replacing: replacing)
      context = { active: active, date: date, user_id: user.id, latest_id: fresh.daily_exercises.maximum(:id),
        predecessor: predecessor, note: note, replacing_id: replacing&.id,
        settings: fresh.attributes.slice(*SETTINGS), difficulty: KindDifficulty.for(fresh),
        provider_state: ProviderState.capture(fresh), focus_areas: automatic && !replacing ? fresh.focus_areas : [],
        kind_rungs: fresh.kind_rungs, guided_passes: GuidedPasses.for(fresh), skill_level: fresh.skill_level,
        evidence: active ? PracticeEvidence.for(fresh, before: date, kinds: KindPreferences.offered_to(fresh).map(&:key),
          initial_ready: predecessor.fetch("initial_ready", false)) : nil }
      context[:reminders] = Reminders.capture(fresh, date: date) if automatic && !replacing
      context.merge!(Findings.capture(fresh, date: date)) if active && automatic && !replacing
      Shared.freeze_context(context)
    end
  end

  def self.paused_concepts(user) = user.concept_masteries.tier_paused.pluck(:language, :concept).to_set

  def self.commit_new(user, context:, judged:, language:, drafted_by:)
    new(user, context, judged, drafted_by).commit_new(language)
  end

  def self.commit_replacement(user, exercise:, claim:, context:, judged:, drafted_by:)
    new(user, context, judged, drafted_by).commit_replacement(exercise, claim)
  end

  def self.capture_addition(user, addition:, claim:)
    Addition.capture(user, addition: addition, claim: claim)
  end

  def self.commit_append(user, addition:, claim:, context:, judged:, drafted_by:)
    Addition.new(user, context, judged, drafted_by).commit(addition, claim)
  end

  def commit_new(language)
    User.transaction do
      fresh = User.lock.find(@user.id)
      active = PracticePolicyMode.active?(fresh)
      existing = fresh.daily_exercises.find_by(date: @context.fetch(:date))
      next outcome(:duplicate, existing) if existing
      next outcome(:superseded) unless current?(fresh, active: active)

      notes = Findings.notes(fresh, @context, @judged, language: language)
      next outcome(:superseded) unless notes

      notes = notes.merge(Reminders.close_used!(fresh, @judged.reminders, date: @context.fetch(:date)))
      exercise = fresh.daily_exercises.create!(date: @context.fetch(:date), language: language,
        **content, plan_notes: notes, generated_at: Time.current)
      record_judge_solves(exercise)
      outcome(:saved, exercise)
    end
  end

  def commit_replacement(exercise, claim)
    User.transaction do
      fresh = User.lock.find(@user.id)
      active = PracticePolicyMode.active?(fresh)
      exercise.with_response_locked do |response|
        next outcome(:superseded, exercise) unless exercise.user_id == fresh.id &&
          exercise.regenerating_since == claim && exercise.id == @context.fetch(:replacing_id) &&
          exercise.date == @context.fetch(:date) && current?(fresh, active: active, replacement: true)
        next outcome(:superseded, exercise) if exercise.addition_pending?
        next outcome(response.replace_blocker, exercise) if response&.replace_blocker

        response&.destroy!
        exercise.forget_learner_note!
        exercise.update!(**content, plan_notes: replacement_notes(exercise), generated_at: Time.current,
          regenerated_at: Time.current, regenerating_since: nil)
        record_judge_solves(exercise)
        outcome(:saved, exercise)
      end
    end
  end

  private

  def content
    note = PracticeSchedule::Note.decode(@judged.plan_notes.fetch("practice_schedule")) if @context.fetch(:active)
    { problem_set: @judged.problem_set, dropped_sections: @judged.dropped_sections,
      plan_notes: @judged.plan_notes, section_order: section_order(note) }
  end

  def section_order(note)
    return ExerciseSection.resolved_keys(@judged.problem_set, daily: DailyKinds.recorded(@judged.plan_notes)) unless PracticeSchedule::Note.single?(note)

    selected = note.fetch("selected_kinds")
    raise ArgumentError, "Generated sections do not match the selected exercise" unless selected.one? && @judged.problem_set.keys.sort == selected.sort

    selected
  end

  def replacement_notes(exercise)
    notes = @judged.plan_notes.except("finding_target", "finding_acceptance", "finding_maintenance").deep_dup
    original = exercise.practice_schedule
    return notes.except("practice_schedule") if original.empty?

    changed = notes.fetch("practice_schedule")
    return notes if PracticeSchedule::Note.single?(changed)

    notes["practice_schedule"] = PracticeSchedule::Note.decode(changed.merge(
      original.slice("sequence", "phase", "regular_kinds", "initial_ready", "continuation")))
    notes
  end
end
