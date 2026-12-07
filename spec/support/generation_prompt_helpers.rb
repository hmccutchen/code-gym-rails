module GenerationPromptHelpers
  PLAN_DEFAULTS = {
    daily_kinds: DailyKinds::DEFAULT, rotation: { pattern: :pattern, third: :challenge, fourth: :plan_review },
    reinforcement: [], due_checks: [], established: [],
    fourth_reinforcement: [], fourth_due_checks: [], fourth_established: [],
    code_review_mode: :application_code, code_review_source: nil, code_review_files: :single, code_review_gotcha: nil, featured_concept: nil,
    scenario_flavor: :general,
    shared_concept: nil, waiting_checks: nil, size: nil
  }.freeze

  # pattern:, third: and fourth: fill the default pair's rotation, so a spec names a day by the kinds in its optional slots.
  def plan_for(**overrides)
    rolled   = overrides.extract!(:pattern, :third, :fourth)
    rotation = overrides.delete(:rotation) || PLAN_DEFAULTS[:rotation].merge(rolled)
    daily    = overrides.fetch(:daily_kinds, PLAN_DEFAULTS[:daily_kinds])

    DailyPlan::Result.new(**PLAN_DEFAULTS.merge(rotation: rotation, selected_kinds: kinds_for_rotation(daily: daily, rotation: rotation), **overrides))
  end

  def kinds_for_rotation(daily:, rotation:)
    chosen = daily.to_h { |kind| [ kind.key.to_sym, kind.key ] }.merge(rotation.compact.transform_values(&:to_s))
    ExerciseSection.layout(daily: daily).filter_map do |slot, eligible|
      next if chosen[slot].nil?

      eligible.find { |kind| kind.key == chosen[slot] } ||
        raise(ArgumentError, "#{chosen[slot].inspect} is not one of: #{eligible.map(&:key).join(', ')}")
    end
  end

  # The real curated method, bound to a service that can never open a connection; never a reimplementation.
  def generation_retention_annotation
    @generation_retention_annotation ||= Class.new(AiService) do
      private def build_connection = nil
    end.new("no-network-key").method(:annotate_retention_concept)
  end

  def render_generation_prompt(user, language = "ruby_rails", history: [], delivered_history: [], difficulty: KindDifficulty.none,
                        ladders: {}, only: nil, fixed_concept: nil, retry_cause: nil, **plan_overrides)
    plan_overrides[:code_review_gotcha] ||= BugHuntGotchas.for_language(language).first if plan_overrides[:code_review_mode] == :bug_hunt
    GenerationPrompt.new(user, language, plan: plan_for(**plan_overrides), history: history, delivered_history: delivered_history,
                         difficulty: difficulty, ladders: ladders,
                         retention_annotation: generation_retention_annotation)
                    .render(only: only, fixed_concept: fixed_concept, retry_cause: retry_cause)
  end

  def generation_schema(user, language = "ruby_rails", only: nil, **plan_overrides)
    GenerationPrompt.new(user, language, plan: plan_for(**plan_overrides), history: [], delivered_history: [],
                         difficulty: KindDifficulty.none, ladders: {},
                         retention_annotation: generation_retention_annotation)
                    .schema(only: only)
  end
end

RSpec.configure do |config|
  config.include GenerationPromptHelpers
end
