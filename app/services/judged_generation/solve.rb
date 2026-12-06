# Design notes: docs/code-notes/app/services/judged_generation/solve.md
JudgedGeneration::Solve = Data.define(
  :section, :attempt, :edit_check, :rung, :locked, :concept, :judged_section,
  :judge_status, :judge_pick, :key_better, :matched, :unsolved_reason, :unsolved_detail,
  :edit_reverted, :revert_reason, :judge_provider, :judge_model, :shipped, :never_shown_reason, :draft_model
) do
  def initialize(draft_model: nil, **) = super
end
