# Design notes: docs/code-notes/app/models/reminder_offer.md
class ReminderOffer
  FIELD = "reminders_used".freeze
  TERM = "term".freeze
  SHAPING_KINDS = %w[misconception concept].freeze
  KINDS = [ *SHAPING_KINDS, TERM ].freeze
  # The two fields responses/_section.html.erb prints for every kind, before and after submission.
  SHOWN_FIELDS = %w[scenario question].freeze
  MAX_SHAPING = 1
  MAX_TERMS = 2

  Use = Data.define(:offered, :ids)

  attr_reader :kind_key, :entries

  def self.for(reminders:, plan:, language:, kind_rungs:, adjustments:)
    return unless reminders.any? && plan.kinds.one?

    kind = plan.kinds.first
    hosts = DayHosts.new(language, mode: plan.code_review_mode, gotcha: plan.code_review_gotcha,
                                   featured_concept: plan.featured_concept, rungs: { kind => kind_rungs.fetch(kind.key) })
    readable = Readable.new(plan, kind, adjustments&.fetch(kind.key))
    kept = reminders.select { |reminder| hosts.can_tag?(kind, reminder[:concept], reminder[:bucket]) && readable.reads?(reminder) }
    new(kind.key, kept.sort_by { |reminder| readable.rank(reminder) }) if kept.any?
  end

  def initialize(kind_key, reminders)
    @kind_key = kind_key
    @entries = reminders.each.with_index(1).map { |reminder, number| reminder.merge(ref: "R#{number}").freeze }.freeze
  end

  def kinds = KINDS & entries.pluck(:kind)

  def used_in(section, claim)
    return [] unless section.is_a?(Hash) && claim.is_a?(Array)

    delivered = claim.uniq.filter_map { |ref| entry(ref) }.select { |reminder| delivered?(reminder, section) }
    terms, shaping = delivered.partition { |reminder| reminder[:kind] == TERM }
    (shaping.first(MAX_SHAPING) + terms.first(MAX_TERMS)).pluck(:ref)
  end

  def use(refs) = Use.new(offered: entries.size, ids: refs.map { |ref| entry(ref).fetch(:id) })

  private

  def entry(ref) = entries.find { |reminder| reminder[:ref] == ref }

  def delivered?(reminder, section)
    return section["concept"] == reminder[:concept] unless reminder[:kind] == TERM

    words = reminder[:term].split.map { |word| Regexp.escape(word) }.join('\s+')
    shown_text(section).match?(/(?<![[:alnum:]_])#{words}(?![[:alnum:]_])/i)
  end

  def shown_text(section) = section.values_at(*SHOWN_FIELDS).grep(String).join("\n")
end
