# Design notes: docs/code-notes/app/models/guided_passes.md
module GuidedPasses
  def self.for(user)
    ExerciseSection.offered.select { |kind| kind.support_variants.any? }.to_h { |kind| [ kind.key, count(user, kind.key) ] }
  end

  def self.count(user, key)
    reviews = user.daily_responses.where.not(submitted_at: nil).joins(:daily_exercise)
      .where("daily_exercises.problem_set -> :key ->> 'support_mode' = :mode", key: key, mode: ExerciseSection::SupportModes::GUIDED)
      .where("jsonb_typeof(daily_responses.ai_review -> :key) = 'object'", key: key)
      .order("daily_responses.date DESC, daily_responses.id DESC").limit(ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT)
      .pluck(:ai_review)
    reviews.take_while { |review| DailyResponse::AI_RATING_FAVORABLE.include?(review.dig(key, "rating")) }.size
  end
  private_class_method :count
end
