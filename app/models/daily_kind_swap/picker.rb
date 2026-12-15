# Design notes: docs/code-notes/app/models/daily_kind_swap/picker.md
class DailyKindSwap::Picker
  HINT_UNTIL_SUBMITTED_DAYS = 5

  Option = Data.define(:kind, :state, :consequences, :marks) do
    def now? = state == :now
    def available? = state == :available
  end

  attr_reader :place, :current, :card_kind, :options, :generation_paused

  # Keyed by card: membership in the row's pair, never position, so a dropped daily section moves no control.
  def self.for_day(user, exercise:, response:)
    return {} if exercise.nil?

    delivered = exercise.active_section_keys
    cards     = exercise.daily_kinds.first(DailyKinds::COUNT).each_with_index.select { |kind, _place| delivered.include?(kind.key) }
    hint_at   = cards.first&.last if hint?(user, response)

    cards.to_h { |kind, place| [ kind.key, new(user, place: place, exercise: exercise, hint: place == hint_at) ] }
  end

  def self.hint?(user, response)
    return false if response&.submitted?

    user.daily_kind_swap_events.none? &&
      user.daily_responses.where.not(submitted_at: nil).count < HINT_UNTIL_SUBMITTED_DAYS
  end
  private_class_method :hint?

  def initialize(user, place:, exercise:, hint: false)
    @user      = user
    @place     = place
    @exercise  = exercise
    @hint      = hint
    @generation_paused = user.paused_generation_at?
    @pair      = DailyKinds.pair(user)
    @current   = @pair[place]
    @card_kind = exercise.daily_kinds[place]
    @options   = ExerciseSection.offered.map { |kind| option(kind) }
  end

  def hint? = @hint

  def version = @user.section_kind_preferences_version

  def exercise_id = @exercise.id

  def draft_scope = @exercise.draft_scope

  def card_shows_current? = @current == @card_kind

  def accent_mark?(option) = option.now? && card_shows_current?

  private

  def option(kind)
    refusal = DailyKindSwap.refusal(@user, place: @place, kind: kind.key)
    marks   = marks_for(kind, refusal)
    return Option.new(kind: kind, state: :now, consequences: nil, marks: marks) if refusal == :unchanged
    return Option.new(kind: kind, state: :disabled, consequences: nil, marks: marks) if refusal

    Option.new(kind: kind, state: :available, consequences: consequences(kind), marks: marks)
  end

  def marks_for(kind, refusal)
    return [ card_shows_current? ? :now : :regular ] if kind == @current

    [ (:today if kind == @card_kind),
      (:already_daily if refusal == :already_daily) ].compact
  end

  def consequences(kind)
    DailyKindSwap::Consequences.for(pair: @pair, place: @place, kind: kind, preferences: preferences,
      practice_policy: practice_policy)
  end

  def preferences = @preferences ||= KindPreferences.for(@user)

  def practice_policy = @practice_policy ||= PracticePolicyMode.display_status(@user)
end
