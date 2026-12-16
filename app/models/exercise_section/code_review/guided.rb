# Design notes: docs/code-notes/app/models/exercise_section/code_review/guided.md
module ExerciseSection::CodeReview::Guided
  include ExerciseSection::SupportModes
  include ExerciseSection::GuidedSteps::Kind

  STEPPED_MODES = %i[application_code test_file schema_review].freeze

  MAX_SHORT_TEXT_LENGTH = 240

  Role = ExerciseSection::GuidedSteps::Role

  STEP_ORDER = [
    Role.new(name: "where", choice: false, asks: "where the problem is in the code",
             rule: "it never names the issue, points at a line or lists candidate issues"),
    Role.new(name: "consequence", choice: true, asks: "what goes wrong because of the issue"),
    Role.new(name: "fix", choice: true, asks: "the fix")
  ].freeze

  STEPS = ExerciseSection::GuidedSteps::Config.new(
    noun: "review", part_count: (STEP_ORDER.size..STEP_ORDER.size), other_option_count: (1..2), step_order: STEP_ORDER,
    short_text_length: MAX_SHORT_TEXT_LENGTH, key_text_length: PlantedKey::MAX_LENGTH, choices: true,
    step_examples: "where the problem is, what goes wrong because of it and how to fix it",
    fit_basis: "the planted issue in the code shown", miss_basis: "to hold for the code shown", reveal_after_first: true
  )

  STEPS_LINE = %(- No option quotes the code. The synthesis asks for the issue, why it matters and the fix in the learner's own ) +
    %(words. "answer_key" still holds "issue", "why_it_matters" and "fix", and each best option agrees with it.)

  def guided_steps = STEPS

  def guided_offered? = false

  def guided_format?(plan:)
    guided_offered? && !ExerciseSection::CodeReview::BugHunt.mode?(plan.code_review_mode) &&
      (!plan.variant_resolved || stepped_format?(plan))
  end

  def stepped_format?(plan) = STEPPED_MODES.include?(plan.code_review_mode) && plan.code_review_files == :single

  def guided_plan?(plan) = plan.support_modes[key] == ExerciseSection::SupportModes::GUIDED

  def stepped_roll(plan) = plan.code_review_files == :single ? plan : plan.with(code_review_files: :single)

  def guided_generation_guidance = "#{super}\n#{STEPS_LINE}\n#{unpointed_line}"

  def guided_judge_line
    named, unnamed = STEP_ORDER.partition(&:choice)
    shown = prose_fields.map { |field| field.tr("_", " ") } + [ "step #{step_numbers(unnamed)}" ]
    "#{super} #{'Step'.pluralize(named.size)} #{step_numbers(named)} name #{named.map { |role| "the #{role.name}" }.to_sentence} " \
      "by design, so only the #{shown.to_sentence(last_word_connector: " and ")} must not name where the issue is."
  end

  def guided_grading_line(section) = (" #{guided_grading_sentence}" if ExerciseSection::SupportModes.guided?(section))

  private

  def unpointed_line
    written = STEP_ORDER.reject(&:choice)
    fields = prose_fields.map { |field| %("#{field}") } + [ %(step #{step_numbers(written)}'s "prompt") ]
    "- The #{fields.to_sentence(last_word_connector: " and ")} never name, quote or point at the line or construct that holds " \
      "the issue, since step #{step_numbers(written)} asks the learner to find it."
  end

  def step_numbers(roles) = roles.map { |role| STEP_ORDER.index(role) + 1 }.to_sentence
end
