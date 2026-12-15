module DailyKindsHelper
  ConsequenceCopy = Data.define(:sentences, :warning)
  MARK_KEYS = { now: :now, regular: :next_set_mark, today: :today_mark, already_daily: :already_daily }.freeze

  def daily_kind_swap_message(outcome)
    return I18n.t(outcome.generation_paused ? "daily_kinds.swap.saved_paused" : "daily_kinds.swap.saved") if outcome.status == :saved

    I18n.t("daily_kinds.swap.refused.#{outcome.reason}")
  end

  def daily_kind_swap_offer(outcome)
    I18n.t("daily_kinds.swap.want_it_today") if outcome.offer_today
  end

  def daily_kind_next_set_line(picker)
    I18n.t(picker.generation_paused ? "daily_kinds.picker.next_set_paused" : "daily_kinds.picker.next_set")
  end

  def daily_kind_next_kind_line(picker)
    I18n.t("daily_kinds.picker.next_kind", kind: daily_kind_name(picker.current)) unless picker.card_shows_current?
  end

  def daily_kind_option_marks(option)
    option.marks.map { |mark| I18n.t("daily_kinds.picker.#{MARK_KEYS.fetch(mark)}") }
  end

  def daily_kind_consequences(facts)
    ConsequenceCopy.new(sentences: daily_kind_consequence_sentences(facts), warning: daily_kind_consequence_warning(facts))
  end

  private

  def daily_kind_consequence_sentences(facts)
    [ (I18n.t("daily_kinds.picker.consequences.weight_#{facts.weight_direction}", kind: daily_kind_name(facts.incoming)) if facts.weight_direction),
      (I18n.t("daily_kinds.picker.consequences.excluded_incoming", kind: daily_kind_name(facts.incoming)) if facts.incoming_excluded) ].compact
  end

  def daily_kind_consequence_warning(facts)
    return [ I18n.t("protected_practice.unavailable") ] if facts.warning_reason == :unavailable
    return [ I18n.t("daily_kinds.picker.consequences.outgoing_excluded", outgoing: daily_kind_name(facts.outgoing)) ] if facts.warning_reason == :excluded

    [ I18n.t("protected_practice.daily_kinds.outgoing", outgoing: daily_kind_name(facts.outgoing)) ]
  end

  def daily_kind_name(kind) = I18n.t("sections.#{kind.key}.name")
end
