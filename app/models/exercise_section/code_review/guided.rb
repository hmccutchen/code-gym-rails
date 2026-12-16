# Design notes: docs/code-notes/app/models/exercise_section/code_review/guided.md
module ExerciseSection::CodeReview::Guided
  include ExerciseSection::SupportModes
  include ExerciseSection::GuidedSteps::Kind

  STEPPED_MODES = %i[application_code test_file schema_review].freeze

  MAX_SHORT_TEXT_LENGTH = 240

  Role = ExerciseSection::GuidedSteps::Role

  SNIPPET_HOLDER = "the line or construct"

  FILES_HOLDER = "the file, line or construct"

  def self.where_role(asks:, holder:)
    Role.new(name: "where", choice: false, asks: asks,
             rule: "it never names, quotes or points at #{holder} that holds the issue, and never lists candidate issues")
  end

  CHOICE_ROLES = [
    Role.new(name: "consequence", choice: true, asks: "what goes wrong because of the issue"),
    Role.new(name: "fix", choice: true, asks: "the fix")
  ].freeze

  STEP_ORDER = [ where_role(asks: "where the problem is in the code", holder: SNIPPET_HOLDER), *CHOICE_ROLES ].freeze

  MULTI_FILE_STEP_ORDER = [ where_role(asks: "which file or files hold the problem and where in them", holder: FILES_HOLDER), *CHOICE_ROLES ].freeze

  STEPS = ExerciseSection::GuidedSteps::Config.new(
    noun: "review", part_count: (STEP_ORDER.size..STEP_ORDER.size), other_option_count: (1..2), step_order: STEP_ORDER,
    short_text_length: MAX_SHORT_TEXT_LENGTH, key_text_length: PlantedKey::MAX_LENGTH, choices: true,
    step_examples: "where the problem is, what goes wrong because of it and how to fix it",
    fit_basis: "the planted issue in the code shown", miss_basis: "to hold for the code shown", reveal_after_first: true
  )

  MULTI_FILE_STEPS = STEPS.with(step_order: MULTI_FILE_STEP_ORDER, fit_basis: "the planted problem in how the files fit together",
                                miss_basis: "to hold for the files shown")

  HOLDERS = { STEPS => SNIPPET_HOLDER, MULTI_FILE_STEPS => FILES_HOLDER }.freeze

  STEPS_LINE = %(- No option quotes the code. The synthesis asks for the issue, why it matters and the fix in the learner's own ) +
    %(words. "answer_key" still holds "issue", "why_it_matters" and "fix", and each best option agrees with it.)

  def guided_steps = STEPS

  def steps_for(file_range:) = multi_file_range?(file_range) ? MULTI_FILE_STEPS : STEPS

  def steps_for_section(section)
    return ExerciseSection::CodeReview::PrReview::Guided::STEPS if ExerciseSection::CodeReview::PrReview.section?(section)

    files(section).any? ? MULTI_FILE_STEPS : STEPS
  end

  def samples_shown?(section_data, review)
    variant = grading_variant(section_data)
    variant ? variant.graded?(review) : super
  end

  def guided_format?(plan:)
    !ExerciseSection::CodeReview::BugHunt.mode?(plan.code_review_mode) && (!plan.variant_resolved || stepped_format?(plan))
  end

  def stepped_format?(plan) = STEPPED_MODES.include?(plan.code_review_mode) && plan.code_review_files == :single

  def steps_built_types = standing_variants.map(&:key)

  def steps_built?(plan) = !ExerciseSection::CodeReview::BugHunt.mode?(plan.code_review_mode)

  def guided_plan?(plan) = plan.support_modes[key] == ExerciseSection::SupportModes::GUIDED

  def stepped_roll(plan) = plan.code_review_files == :single ? plan : plan.with(code_review_files: :single)

  def guided_generation_guidance(config = STEPS) = "#{super}\n#{STEPS_LINE}\n#{unpointed_line(config)}"

  def guided_judge_line(config = STEPS)
    named, unnamed = config.step_order.partition(&:choice)
    shown = prose_fields.map { |field| field.tr("_", " ") } + [ "step #{step_numbers(unnamed, config)}" ]
    "#{super} #{'Step'.pluralize(named.size)} #{step_numbers(named, config)} name #{named.map { |role| "the #{role.name}" }.to_sentence} " \
      "by design, so only the #{shown.to_sentence(last_word_connector: " and ")} must not name where the issue is."
  end

  def guided_grading_line(section)
    " #{guided_grading_sentence(steps_for_section(section))}" if ExerciseSection::SupportModes.guided?(section)
  end

  private

  def unpointed_line(config)
    fields = prose_fields.map { |field| %("#{field}") }.to_sentence(last_word_connector: " and ")
    "- The #{fields} never name, quote or point at #{HOLDERS.fetch(config)} that holds the issue, since step " \
      "#{step_numbers(config.step_order.reject(&:choice), config)} asks the learner to find it."
  end

  def step_numbers(roles, config) = roles.map { |role| config.step_order.index(role) + 1 }.to_sentence
end
