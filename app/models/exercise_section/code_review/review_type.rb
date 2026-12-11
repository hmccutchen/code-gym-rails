# Design notes: docs/code-notes/app/models/exercise_section/code_review/review_type.md
class ExerciseSection::CodeReview::ReviewType
  attr_reader :key

  def initialize(key:, files:, mode: nil)
    @key = key.freeze
    @files = files
    @mode = mode
    freeze
  end

  def family = ExerciseSection::CodeReview.family

  def plan_fields(roll_mode:, source_for:, **)
    mode = @mode || roll_mode.call
    source = source_for.call(mode) if @files == :single
    { code_review_mode: mode, code_review_source: source, code_review_files: @files, variant_resolved: true }
  end

  def eligible_context?(rung:, **)
    @files == :single || ExerciseSection::CodeReview.multi_file_range?(ExerciseSection::CodeReview.file_range(files: @files, rung: rung, mode: @mode))
  end

  def delivered?(section, plan:)
    return false unless plan && section.is_a?(Hash) && plan.code_review_files == @files
    return false if ExerciseSection::CodeReview::PrReview.section?(section) || ExerciseSection::CodeReview::BugHunt.section?(section)
    return false unless (@files == :multi) == ExerciseSection::CodeReview.files(section).any?

    mode = plan.code_review_mode
    @mode ? mode == @mode : ExerciseSection::CodeReview.multi_file_mode?(mode) && !ExerciseSection::CodeReview.ingest_variant?(mode: mode)
  end
end
