require "rails_helper"

RSpec.describe PrReviewPrompt do
  let(:pr_review) { ExerciseSection::CodeReview::PrReview }

  def judged_section(rung)
    section = FakeService::PrReview.section("flawed")
    ExerciseSection::CodeReview.reject_unusable!(section, language: "ruby_rails", file_range: 2..2, mode: :pr_review, variant_target: "flawed")
    section.merge!("review_variant" => "pr_review", "pitched_at" => rung)
  end

  KindDifficulty::LEVELS.each do |rung|
    it "renders the judge's request at #{rung} exactly as recorded" do
      section = judged_section(rung)
      attachment = "\n\n#{ExerciseSection::CodeReview.judge_attachment(section)}"

      request = described_class.judge(section: section, attachment: attachment, rung: rung)

      expect(request).to eq(SectionJudgePrompt.generate(kind: ExerciseSection::CodeReview, section: section, rung: rung, locked: false))
      expect_prompt_snapshot("judge__code_review_pr_review_#{rung}__system", request.fetch(:system))
      expect_prompt_snapshot("judge__code_review_pr_review__prompt", request.fetch(:prompt))
    end

    it "renders the grading request at #{rung} exactly as recorded" do
      section = FakeService::PrReview.section("acceptable").merge("review_variant" => "pr_review", "pitched_at" => rung)

      expect_prompt_snapshot("review__code_review_pr_review_#{rung}__prompt", described_class.grading(key: "code_review", section: section))
    end
  end

  it "is the prompt class for both PR Review variants, which keep no prompt text of their own" do
    expect(VariantPrompts.for(pr_review::Judgment)).to eq(described_class)
    expect(VariantPrompts.for(pr_review::Grading)).to eq(described_class)
    expect(pr_review::Judgment).not_to respond_to(:request)
    expect(pr_review::Grading).not_to respond_to(:request_prompt)
  end
end
