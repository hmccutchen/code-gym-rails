require "rails_helper"

RSpec.describe ExerciseSection::Debugging::Judgment do
  described_class::DEFECTS.each do |defect, principle|
    it "rejects #{defect} under #{principle} and retries with the defect's own line" do
      raw = { "status" => "reject", "defect" => defect, "evidence" => "the symptom", "reason" => "It shows the defect." }
      verdict = JudgeVerdict.parse(raw, kind: ExerciseSection::Debugging, section: {})

      expect(verdict.principle).to eq(principle)
      expect(verdict.retry_cause).to eq("debugging.#{defect}")
      expect(GenerationPrompt::RetryReasons.line(verdict.retry_cause)).to be_present
    end
  end

  it "gives a keep no retry cause" do
    verdict = JudgeVerdict.parse({ "status" => "keep", "reason" => "The log narrows it." }, kind: ExerciseSection::Debugging, section: {})

    expect(verdict.retry_cause).to be_nil
  end
end
