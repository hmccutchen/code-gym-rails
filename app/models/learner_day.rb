# Design notes: docs/code-notes/app/models/learner_day.md
module LearnerDay
  Signals = Data.define(:duck_turns, :cleared, :too_hard)
  ExplainBox = Data.define(:state, :question, :choices, :default_section, :text, :reply, :note_id, :stamp)
  ReplyView = Data.define(:state, :sound, :correction, :ask)
  ExplainChoice = Data.define(:section, :concept, :question)

  def self.default_section(day, tags:, recent:)
    options = ExplainQuestion.options(tags: tags)
    default_option(day, options, recent)&.section
  end

  def self.explain_box(day, tags:, history:, closed:)
    options = ExplainQuestion.options(tags: tags)
    return if options.empty?

    choices = options.map { |option| choice(option, history) }
    default = default_option(day, options, history.recent).section
    ExplainBox.new(state: closed ? :closed : :open, question: choices.find { |held| held.section == default }.question,
                   choices: choices, default_section: default, text: nil, reply: nil, note_id: nil, stamp: nil)
  end

  def self.saved_box(section:, concept:, phrasing:, text:, reply:, note_id:, stamp:)
    ExplainBox.new(state: :saved, question: ExplainQuestion.text(phrasing, concept), choices: [], default_section: section,
                   text: text, reply: reply, note_id: note_id, stamp: stamp)
  end

  def self.default_option(day, options, recent)
    return if options.empty?

    ExplainQuestion.default(options: options, recent: recent, duck_turns: day.duck_turns, cleared: day.cleared, too_hard: day.too_hard)
  end

  def self.choice(option, history)
    phrasing = ExplainQuestion.phrasing(history.counts.fetch(option.concept, 0))
    ExplainChoice.new(section: option.section, concept: option.concept, question: ExplainQuestion.text(phrasing, option.concept))
  end
  private_class_method :default_option, :choice
end
