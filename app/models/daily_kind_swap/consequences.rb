# Design notes: docs/code-notes/app/models/daily_kind_swap/consequences.md
class DailyKindSwap::Consequences
  Result = Data.define(:incoming, :outgoing, :weight_direction, :incoming_excluded, :warning_reason)

  def self.for(pair:, place:, kind:, preferences:, practice_policy:)
    new(pair: pair, place: place, kind: kind, preferences: preferences, practice_policy: practice_policy).result
  end

  def initialize(pair:, place:, kind:, preferences:, practice_policy:)
    @kind        = kind
    @outgoing    = pair[place]
    @preferences = preferences
    @practice_policy = practice_policy
  end

  def result
    Result.new(incoming: @kind, outgoing: @outgoing, weight_direction: weight_direction,
               incoming_excluded: @preferences.excluded?(@kind), warning_reason: warning_reason)
  end

  private

  def weight_direction
    multiplier = @preferences.multiplier_for(@kind)
    return if multiplier == KindPreferences::DEFAULT_MULTIPLIER

    multiplier > KindPreferences::DEFAULT_MULTIPLIER ? :more : :less
  end

  def warning_reason
    return :unavailable if @practice_policy == :unavailable
    return :excluded if @preferences.excluded?(@outgoing)

    :eligible
  end
end
