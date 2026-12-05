# Inputs are only kind, provider label, surface and times, so no provider text, status code or key can reach a person.
class ProviderFailureText
  SURFACES = %i[generation regeneration review review_partial duck follow_up alternate critique reference key_save explanation_reply].freeze

  attr_reader :kind

  def initialize(kind, provider:, surface:, failed_at:, zone:, now: Time.current, retry_after: nil)
    @kind        = ProviderFailure.kind?(kind) ? kind.to_s : "other"
    @provider    = AiProvider.label(provider)
    @surface     = surface.to_sym
    @failed_at   = failed_at || now
    @zone        = zone
    @now         = now
    @retry_after = retry_after
    @reset_at    = ResetClock.reset_at(@kind, provider: provider, failed_at: @failed_at, retry_after: retry_after)
  end

  def full
    [ title, saved, reset, next_step ].compact.join(" ")
  end

  def brief
    [ title, reset || next_step ].compact.join(" ")
  end

  def reset_passed? = @reset_at.present? && @now >= @reset_at

  def title
    entry(:title, outcome: I18n.t("provider_failures.outcomes.#{@surface}"))
  end

  private

  def saved
    I18n.t("provider_failures.saved.#{@surface}", default: nil)
  end

  def reset
    return if @reset_at.nil?
    return entry(:reset_passed) if reset_passed?

    local = @reset_at.in_time_zone(@zone)
    entry(:reset_at, time: local.strftime("%-l:%M %P"), day: local.strftime("%A"), wait: wait_in_words)
  end

  # Omitted once the reset has passed, since "try again after that" would point at a time already behind the reader.
  def next_step
    return if reset_passed?

    entry(:next, optional: true)
  end

  def wait_in_words
    minutes = ((@reset_at - @now) / 60).ceil
    minutes <= 1 ? "a minute" : "#{minutes} minutes"
  end

  def entry(name, optional: false, **interpolations)
    key = "provider_failures.#{@kind}.#{name}"
    return if optional && !I18n.exists?(key)

    I18n.t(key, provider: @provider, **interpolations)
  end
end
