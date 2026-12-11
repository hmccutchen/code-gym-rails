require "rails_helper"

RSpec.describe LearnLessons do
  describe ".for_kind" do
    it "names the reasoning guide a System Design exercise links to" do
      expect(described_class.for_kind("system_design")).to eq("designing_from_requirements")
      expect(described_class.for_kind(:system_design)).to eq("designing_from_requirements")
    end

    it "names no lesson for a kind without one" do
      expect(described_class.for_kind("code_review")).to be_nil
    end

    it "links only registered kinds, each to at most one lesson" do
      kinds = described_class::LESSONS.values.flat_map { |lesson| lesson.fetch(:kinds, []) }

      expect(kinds - ExerciseSection.keys.map(&:to_s)).to eq([])
      expect(kinds).to eq(kinds.uniq)
    end
  end

  describe "designing_from_requirements" do
    let(:lesson) { described_class.find("designing_from_requirements") }

    it "sits in the reading and reasoning group" do
      expect(lesson[:group]).to eq("meta_skill")
    end

    it "has a mental model, a worked example, reasoning questions, common mistakes and a takeaway, in that order" do
      expect(lesson[:sections].map { |section| section[:heading] }).to eq(
        [ "The mental model", "Worked example", "Questions to ask yourself", "Common mistakes", "The takeaway" ]
      )
    end

    it "uses a worked example unrelated to the exercises' fixtures" do
      example = lesson[:sections].find { |section| section[:heading] == "Worked example" }
      text = example[:blocks].flatten.join(" ").downcase

      expect(text).not_to include("webhook", "lunch", "invoice", "warehouse", "notification")
    end

    it "states that reading it is optional" do
      expect(lesson[:summary]).to match(/optional/i)
    end
  end
end
