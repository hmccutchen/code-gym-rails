class LevelSuggestion
  # Principal is only ever set by hand, so senior is the top step and no suggestion leaves or reaches it.
  LADDER = (KindDifficulty::LEVELS - [ "principal_engineer" ]).freeze
  WINDOW = 5
  FAVOURABLE_NEEDED = 4
  UPWARD_CONCEPTS = 2
  VETO_WINDOW = 3
  VETO_TOO_HARD = 2
  STEP_BACK_WINDOW = 3
  STEP_BACK_TOO_HARD = 2
  STEP_BACK_CONCEPTS = 2
  EVIDENCE_DAYS = 180
  FRESHNESS_DAYS = 30
  IN_PLACE_ANSWERS = 3

  Result = Data.define(:date, :level, :ai_rating, :self_rating, :concept, :bucket, :contested, :aids, :demand_status) do
    def initialize(concept: nil, bucket: nil, contested: false, aids: nil, demand_status: nil, **) = super

    # The AI rating alone, unlike ReviewedSectionResults.favourable?: docs/code-notes/app/models/level_suggestion.md
    def ai_favourable? = ReviewedSectionResults.at_or_above?(ai_rating, ReviewedSectionResults::FAVOURABLE_BAR)
    def without_recorded_help? = aids&.no_help_recorded?
    def too_hard? = ReviewedSectionResults.too_hard?(self_rating)
  end

  Step = Data.define(:kind, :from, :to, :results_at_level, :favourable, :too_hard)
  Proposal = Data.define(:basis, :steps)
  Summary = Data.define(:window_size, :favourable, :too_hard_latest3, :newest_result_on)

  Help = Data.define(:hint, :reference, :duck, :none, :unknown)
  Breadth = Data.define(:results, :concepts, :untagged, :oldest_on, :newest_on, :help, :demand)

  def self.for(user, evidence: Evidence.for(user))
    Time.use_zone(user.effective_time_zone) do
      proposal(levels: user.kind_rungs, locked: user.locked_section_kinds,
        results: evidence.results, cutoffs: user.level_suggestion_cutoffs, today: Date.current)
    end
  end

  def self.proposal(levels:, locked:, results:, cutoffs:, today: Date.current)
    new(levels: levels, locked: locked, results: results, cutoffs: cutoffs, today: today).proposal
  end

  def self.summary(kind:, level:, results:, cutoffs:, today: Date.current)
    new(levels: { kind => level }, locked: [], results: results, cutoffs: cutoffs, today: today).summary(kind)
  end

  def self.breadth(proposal:, results:, cutoffs:, today: Date.current)
    reader = new(levels: proposal.steps.to_h { |step| [ step.kind, step.from ] }, locked: [], results: results, cutoffs: cutoffs, today: today)
    window = proposal.basis == :struggling ? STEP_BACK_WINDOW : WINDOW
    proposal.steps.to_h { |step| [ step.kind, reader.breadth(step.kind, window: window) ] }
  end

  def self.stale_steps?(user, steps)
    return false if steps.empty?

    return true unless user.suggests_level_moves?

    reader = new(levels: user.kind_rungs, locked: user.locked_section_kinds,
      results: Evidence.for(user).results, cutoffs: user.level_suggestion_cutoffs, today: Date.current)
    steps.any? { |step| !reader.eligible_step?(step) }
  end

  def self.cutoff_date(entry, level:)
    return unless entry.is_a?(Hash) && entry["level"] == level

    Date.iso8601(entry["through"].to_s)
  rescue Date::Error
    nil
  end

  def initialize(levels:, locked:, results:, cutoffs:, today:)
    @levels = levels
    @locked = locked
    @results = results
    @cutoffs = cutoffs
    @today = today
  end

  def proposal
    struggling || own
  end

  def eligible_step?(shown)
    return false unless candidates.include?(shown.kind) && @levels[shown.kind] == shown.from

    upward = LADDER.index(shown.to) > LADDER.index(shown.from)
    current = upward ? up_step(shown.kind) : back_step(shown.kind)
    current&.to == shown.to
  end

  def summary(key)
    at_level = evidence(key)
    window = at_level.first(WINDOW)
    Summary.new(window_size: window.size, favourable: window.count(&:ai_favourable?),
                too_hard_latest3: at_level.first(STEP_BACK_WINDOW).count(&:too_hard?),
                newest_result_on: at_level.first&.date)
  end

  def breadth(key, window:)
    entries = evidence(key).first(window)
    identities = identities_for(key, entries)
    Breadth.new(results: entries.size, concepts: identities.uniq.size, untagged: entries.size - identities.size,
      oldest_on: entries.last&.date, newest_on: entries.first&.date, help: help_for(entries), demand: demand_for(entries))
  end

  def successful_breadth?(key)
    entries = evidence(key).first(WINDOW).select(&:ai_favourable?)
    identities_for(key, entries).uniq.size >= UPWARD_CONCEPTS
  end

  def contested_window?(key, window:)
    evidence(key).first(window).any?(&:contested)
  end

  private

  def identities_for(key, entries)
    entries.filter_map do |entry|
      [ entry.bucket, entry.concept ] if ConceptBucket.valid_kind_identity?(kind: key, concept: entry.concept, bucket: entry.bucket)
    end
  end

  def demand_for(entries)
    counts = DemandJudgment::STATUSES.index_with { |status| entries.count { |entry| entry.demand_status == status } }
    counts.merge("unverified" => entries.size - counts.values.sum)
  end

  def help_for(entries)
    known = entries.filter_map(&:aids).select(&:recorded)
    Help.new(hint: known.count(&:hint?), reference: known.count(&:reference?), duck: known.count(&:duck?),
      none: known.count(&:no_help_recorded?), unknown: entries.size - known.size)
  end

  def struggling
    step = candidates.lazy.filter_map { |key| back_step(key) }.first
    step && Proposal.new(basis: :struggling, steps: [ step ])
  end

  # One card moves every kind it lists to the same level, so only the first qualifying kind's rung is offered.
  def own
    steps = candidates.filter_map { |key| up_step(key) }
    Proposal.new(basis: :own, steps: steps.select { |step| step.from == steps.first.from }) if steps.any?
  end

  def candidates
    ExerciseSection.keys.select { |key| LADDER.include?(@levels[key]) && @locked.exclude?(key) }
  end

  def up_step(key)
    rank = LADDER.index(@levels[key])
    return if rank == LADDER.size - 1

    at_level = evidence(key)
    return unless fresh?(at_level)

    window = at_level.first(WINDOW)
    return if contested_window?(key, window: WINDOW)
    return unless successful_breadth?(key)
    return unless window.any? { |result| result.ai_favourable? && result.without_recorded_help? }

    too_hard = at_level.first(VETO_WINDOW).count(&:too_hard?)
    return unless window.size == WINDOW && window.count(&:ai_favourable?) >= FAVOURABLE_NEEDED && too_hard < VETO_TOO_HARD

    step(key, LADDER[rank + 1], at_level, too_hard)
  end

  # The engineer's too_hard proposes the move; AI ratings of solid or better on every one of them veto it.
  def back_step(key)
    rank = LADDER.index(@levels[key])
    return if rank.zero?

    at_level = evidence(key)
    return if contested_window?(key, window: STEP_BACK_WINDOW)

    hard = at_level.first(STEP_BACK_WINDOW).select(&:too_hard?)
    return if hard.size < STEP_BACK_TOO_HARD || hard.all?(&:ai_favourable?)
    return unless fresh?(at_level)

    identities = hard.filter_map do |entry|
      [ entry.concept, entry.bucket ] if ConceptBucket.valid_identity?(concept: entry.concept, bucket: entry.bucket)
    end
    return if identities.uniq.size < STEP_BACK_CONCEPTS

    step(key, LADDER[rank - 1], at_level, hard.size)
  end

  def step(key, to, at_level, too_hard)
    Step.new(kind: key, from: @levels[key], to: to, results_at_level: at_level.size,
             favourable: at_level.first(WINDOW).count(&:ai_favourable?), too_hard: too_hard)
  end

  def evidence(key)
    level = @levels[key]
    through = self.class.cutoff_date(@cutoffs[key], level: level)
    @results.fetch(key, []).select do |result|
      result.level == level && (through.nil? || result.date > through) &&
        ((@today - EVIDENCE_DAYS + 1)..@today).cover?(result.date)
    end.sort_by(&:date).reverse.uniq(&:date)
  end

  def fresh?(results) = results.first && results.first.date >= @today - FRESHNESS_DAYS + 1
end
