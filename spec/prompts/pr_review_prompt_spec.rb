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

  def judge_system = described_class.judge(section: judged_section("senior"), attachment: "", rung: "senior").fetch(:system)

  def grading_prompt = described_class.grading(key: "code_review", section: FakeService::PrReview.section("acceptable").merge("pitched_at" => "senior"))

  it "asks the judge for 80% of each prose limit its reply is checked against, from the constants the checks read" do
    { "MAX_REASON_LENGTH" => [ "a reason explaining the trace in at most 800 characters",
                               "give a principle, then evidence and a reason of at most 800 characters each",
                               "each issue's evidence at most 800 characters" ],
      "MAX_SCENARIO_LENGTH" => [ "the scenario at most 800 characters" ],
      "MAX_QUESTION_LENGTH" => [ "the question at most 800 characters" ],
      "MAX_OUTCOME_LENGTH" => [ %(Give "expected" and "observed" as JSON strings of at most 800 characters each) ] }.each do |constant, lines|
      stub_const("ExerciseSection::CodeReview::PrReview::#{constant}", 1000)
      stub_const("ExerciseSection::CodeReview::PrReview::Judgment::EDIT_LIMITS",
                 { "scenario" => pr_review::MAX_SCENARIO_LENGTH, "question" => pr_review::MAX_QUESTION_LENGTH })

      expect(judge_system).to include(*lines)
    end
  end

  it "gives the judge the real limit on a copied quote and the one-line rule every text check holds" do
    stub_const("ExerciseSection::CodeReview::PrReview::MAX_QUOTE_LENGTH", 987)

    expect(judge_system).to include("quote the entire code line, at most 987 characters,",
                                    "Write every text value on one line, with no line break or other control character.")
  end

  it "asks the grader for 80% of the feedback limit its reply is checked against, on one line" do
    stub_const("ExerciseSection::CodeReview::PrReview::MAX_REASON_LENGTH", 1000)

    expect(grading_prompt).to include("Write each qualitative dimension as one statement on one line, with no line break " \
                                      "or other control character, in at most 800 characters.")
  end

  it "is the prompt class for both PR Review variants, which keep no prompt text of their own" do
    expect(VariantPrompts.for(pr_review::Judgment)).to eq(described_class)
    expect(VariantPrompts.for(pr_review::Grading)).to eq(described_class)
    expect(pr_review::Judgment).not_to respond_to(:request)
    expect(pr_review::Grading).not_to respond_to(:request_prompt)
  end
end
