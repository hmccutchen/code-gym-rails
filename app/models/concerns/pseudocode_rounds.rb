# Design notes: docs/code-notes/app/models/concerns/pseudocode_rounds.md
module PseudocodeRounds
  extend ActiveSupport::Concern

  def pseudocode_round(section)
    pseudocode_rounds[section.to_s] || {}
  end

  # Keyed on the timestamp: a critique that found no gaps stores [], which is not present?.
  def critiqued?(section)
    pseudocode_round(section)["critiqued_at"].present?
  end

  def translated?(section)
    pseudocode_round(section)["translated_at"].present?
  end

  def merge_pseudocode_round!(section, attrs)
    rounds = pseudocode_rounds.deep_dup
    rounds[section.to_s] = (rounds[section.to_s] || {}).merge(attrs).compact
    update!(pseudocode_rounds: rounds)
  end

  # Under the row lock: a critique round can be in flight, and this read-modify-write would overwrite it.
  def record_translation!(section, code:, pseudocode:)
    with_lock do
      merge_pseudocode_round!(section,
        "generated_code"  => code,
        "translated_from" => pseudocode,
        "translated_at"   => Time.current.iso8601)
    end
  end

  def pseudocode_critique_claimed?(section)
    claimed_at = pseudocode_round(section)["critique_claimed_at"]
    return false if claimed_at.blank?

    Time.zone.parse(claimed_at) > DailyResponse::REVIEW_CLAIM_STALE_AFTER.ago
  end

  def claim_pseudocode_critique!(section, shown_scope:)
    token = Time.current.iso8601(6)
    daily_exercise.with_response_locked do |locked|
      next [ nil, :stale ] unless locked&.id == id && daily_exercise.draft_scope == shown_scope.to_s
      next [ nil, :already_checked ] if locked.critiqued?(section)
      next [ nil, :check_running ] if locked.pseudocode_critique_claimed?(section)

      locked.merge_pseudocode_round!(section, "critique_claimed_at" => token)
      [ token, nil ]
    end
  end

  def record_pseudocode_critique!(section, token, pseudocode:, gaps_found:, gaps:)
    with_lock do
      next false unless holds_pseudocode_critique?(section, token)

      merge_pseudocode_round!(section, "initial_pseudocode" => pseudocode, "gaps_found" => gaps_found, "critique" => gaps,
                                       "critiqued_at" => Time.current.iso8601, "critique_claimed_at" => nil)
      true
    end
  end

  def release_pseudocode_critique!(section, token)
    with_lock do
      merge_pseudocode_round!(section, "critique_claimed_at" => nil) if holds_pseudocode_critique?(section, token)
    end
  end

  private

  def holds_pseudocode_critique?(section, token) = token.present? && pseudocode_round(section)["critique_claimed_at"] == token
end
