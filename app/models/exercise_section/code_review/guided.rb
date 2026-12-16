# Design notes: docs/code-notes/app/models/exercise_section/code_review/guided.md
module ExerciseSection::CodeReview::Guided
  include ExerciseSection::SupportModes
  include ExerciseSection::GuidedSteps::Kind

  STEPPED_MODES = %i[application_code test_file schema_review].freeze

  MAX_SHORT_TEXT_LENGTH = 240

  STEPS = ExerciseSection::GuidedSteps::Config.new(
    noun: "review", part_count: (3..3), other_option_count: (1..2),
    short_text_length: MAX_SHORT_TEXT_LENGTH, key_text_length: PlantedKey::MAX_LENGTH, choices: true,
    step_examples: "where the problem is, what goes wrong because of it and how to fix it",
    fit_basis: "the planted issue in the code shown", miss_basis: "to hold for the code shown"
  )

  STEPS_LINE = %(- Write the three steps in this order. Step 1 is a written step asking where the problem is in the code; it ) +
    %(never names the issue, points at a line or lists candidate issues. Step 2 is a choice about what goes wrong because of ) +
    %(the issue, and step 3 a choice about the fix; no option quotes the code. The synthesis asks for the issue, why it ) +
    %(matters and the fix in the learner's own words. "answer_key" still holds "issue", "why_it_matters" and "fix", and ) +
    %(each best option agrees with it.)

  def guided_steps = STEPS

  def guided_offered? = false

  def guided_format?(plan:)
    guided_offered? && !ExerciseSection::CodeReview::BugHunt.mode?(plan.code_review_mode) &&
      (!plan.variant_resolved || stepped_format?(plan))
  end

  def stepped_format?(plan) = STEPPED_MODES.include?(plan.code_review_mode) && plan.code_review_files == :single

  def guided_plan?(plan) = plan.support_modes[key] == ExerciseSection::SupportModes::GUIDED

  def stepped_roll(plan) = plan.code_review_files == :single ? plan : plan.with(code_review_files: :single)

  def guided_generation_guidance = "#{super}\n#{STEPS_LINE}"

  def guided_unusable_reason(section) = super || step_order_reason(section[ExerciseSection::GuidedSteps::FIELD])

  def guided_grading_line(section) = (" #{guided_grading_sentence}" if ExerciseSection::SupportModes.guided?(section))

  private

  def step_order_reason(parts)
    return "step 1 offers options, and it must be a written answer" if ExerciseSection::GuidedSteps.choice?(parts.first)

    written = parts.drop(1).index { |part| !ExerciseSection::GuidedSteps.choice?(part) }
    "step #{written + 2} is a written answer, and it must offer options" if written
  end
end
