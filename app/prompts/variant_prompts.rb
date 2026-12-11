module VariantPrompts
  BY_VARIANT = {
    ExerciseSection::CodeReview::PrReview::Judgment => PrReviewPrompt,
    ExerciseSection::CodeReview::PrReview::Grading => PrReviewPrompt,
    ExerciseSection::Debugging::Judgment => DebuggingPrompt
  }.freeze

  def self.for(variant) = BY_VARIANT.fetch(variant)
end
