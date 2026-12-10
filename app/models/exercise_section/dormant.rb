# Design notes: docs/code-notes/app/models/exercise_section/dormant.md
module ExerciseSection::Dormant
  def offered? = false

  def generation_guidance(**) = refuse_dormant!(:generation_guidance)

  def schema_fragment(**) = refuse_dormant!(:schema_fragment)

  def practice_guidance(**) = refuse_dormant!(:practice_guidance)

  def difficulty_definition(**) = refuse_dormant!(:difficulty_definition)

  def judge_task = refuse_dormant!(:judge_task)

  def review_context(**) = refuse_dormant!(:review_context)

  private

  def refuse_dormant!(hook)
    raise ExerciseSection::DormantKindError, "#{name} is not offered yet, so nothing may call .#{hook}"
  end
end
