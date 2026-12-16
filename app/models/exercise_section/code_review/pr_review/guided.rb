# Design notes: docs/code-notes/app/models/exercise_section/code_review/pr_review/guided.md
module ExerciseSection::CodeReview::PrReview::Guided
  PrReview = ExerciseSection::CodeReview::PrReview
  GuidedSteps = ExerciseSection::GuidedSteps
  Role = GuidedSteps::Role

  STEP_ORDER = [
    Role.new(name: "where", choice: false, asks: "whether anything blocks merging and, if so, where",
             rule: "it reads the same whether or not anything blocks merging, and never names, quotes or points at a file, line or construct"),
    Role.new(name: "consequence", choice: true, asks: "what goes wrong against the requirements, if anything"),
    Role.new(name: "fix", choice: true, asks: "what the review should ask for")
  ].freeze

  STEPS = ExerciseSection::CodeReview::Guided::STEPS.with(step_order: STEP_ORDER, fit_basis: "the change against its stated requirements",
                                                         miss_basis: "to hold for the change against its stated requirements")

  FIXED_OPTIONS = { "consequence" => "Nothing: it meets every requirement", "fix" => "Approve: nothing blocks merging" }.freeze

  ACCEPTABLE = PrReview::CASES.first

  STEPS_LINE = %(- No option quotes the code. The synthesis asks for the review decision, the evidence for it and, if something ) +
    %(blocks merging, the change to ask for, in the learner's own words. "answer_key" still holds ) +
    %(#{PrReview::KEY_FIELDS.map { |field| %("#{field}") }.to_sentence(last_word_connector: " and ")}, and each best option agrees with it.)

  def self.guidance(target)
    [ GuidedSteps::Generation.guidance(ExerciseSection::CodeReview.key, STEPS), STEPS_LINE, fixed_options_line(target) ].join("\n")
  end

  def self.schema_fields = GuidedSteps::Generation.schema_fields(STEPS)

  def self.fixed_options_line(target)
    offers = FIXED_OPTIONS.map { |name, phrase| %(step #{step_number(name)} offers "#{phrase}") }.join(" and ")
    place = target == ACCEPTABLE ? %(each is its step's "best_option") : %(each goes in its step's "other_options")
    "- #{offers.upcase_first}, each exactly once and word for word. For this #{target} target, #{place}."
  end

  def self.steps_mismatch(section, target:)
    FIXED_OPTIONS.lazy.filter_map { |name, phrase| fixed_option_mismatch(section[GuidedSteps::FIELD], name, phrase, target) }.first
  end

  def self.fixed_option_mismatch(parts, name, phrase, target)
    number = step_number(name)
    part = parts[number - 1]
    count = [ part["best_option"], *part["other_options"] ].count { |option| option.strip == phrase }
    return %(step #{number} offers "#{phrase}" #{count} times, and it must offer it once) unless count == 1

    best = part["best_option"].strip == phrase
    return if best == (target == ACCEPTABLE)

    best ? %(step #{number} makes "#{phrase}" its best option, and the change has a blocker) :
      %(step #{number} does not make "#{phrase}" its best option, and nothing blocks merging)
  end

  def self.step_number(name) = STEP_ORDER.index { |role| role.name == name } + 1

  private_class_method :fixed_options_line, :fixed_option_mismatch
end
