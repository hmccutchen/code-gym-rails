require "rails_helper"

RSpec.describe LearnLessons do
  describe ".for_kind" do
    it "names the reasoning guide a System Design exercise links to" do
      expect(described_class.for_kind("system_design")).to eq("designing_from_requirements")
      expect(described_class.for_kind(:system_design)).to eq("designing_from_requirements")
    end

    it "names the reasoning guide a Debugging exercise links to" do
      expect(described_class.for_kind("debugging")).to eq("debugging_from_symptoms")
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

  describe ".for_guided_kind" do
    it "names the reading lesson for a Guided Code Review section and nothing for other kinds" do
      expect(described_class.for_guided_kind("code_review")).to eq("reading_unfamiliar_code")
      expect(described_class.for_guided_kind(:system_design)).to be_nil
    end

    it "lists only registered kinds, and never a kind that already has a guide, so a card shows at most one link" do
      guided = described_class::LESSONS.values.flat_map { |lesson| lesson.fetch(:guided_kinds, []) }
      always = described_class::LESSONS.values.flat_map { |lesson| lesson.fetch(:kinds, []) }

      expect(guided - ExerciseSection.keys.map(&:to_s)).to eq([])
      expect(guided).to eq(guided.uniq)
      expect(guided & always).to eq([])
    end
  end

  describe ".section?" do
    it "finds a heading only in its own lesson" do
      expect(described_class.section?("debugging_from_symptoms", "Common mistakes")).to be(true)
      expect(described_class.section?("reading_unfamiliar_code", "Common mistakes")).to be(false)
      expect(described_class.section?("no_such_lesson", "Common mistakes")).to be(false)
    end

    it "anchors a heading on its parameterized text" do
      expect(described_class.section_anchor("Questions to ask yourself")).to eq("questions-to-ask-yourself")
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

  describe "reading_unfamiliar_code" do
    let(:lesson) { described_class.find("reading_unfamiliar_code") }

    it "uses a worked example unrelated to the Code Review fixtures" do
      example = lesson[:sections].find { |section| section[:heading] == "Worked example" }
      text = example[:blocks].flatten.join(" ").downcase

      expect(text).not_to include("loyalty", "lifetime", "tier", "booking", "slot", "customer")
    end
  end

  describe "debugging_from_symptoms" do
    let(:lesson) { described_class.find("debugging_from_symptoms") }

    it "sits in the reading and reasoning group and links the debugging kind" do
      expect(lesson[:group]).to eq("meta_skill")
      expect(lesson[:kinds]).to eq(%w[debugging])
    end

    it "has a mental model, a worked example, reasoning questions, common mistakes and a takeaway, in that order" do
      expect(lesson[:sections].map { |section| section[:heading] }).to eq(
        [ "The mental model", "Worked example", "Questions to ask yourself", "Common mistakes", "The takeaway" ]
      )
    end

    it "uses a worked example unrelated to the exercises' fixtures and concept cases" do
      example = lesson[:sections].find { |section| section[:heading] == "Worked example" }
      text = example[:blocks].flatten.join(" ").downcase

      expect(text).not_to include("time zone", "timezone", "duplicate charge", "stampede", "migration", "retry", "retried")
    end

    it "states that reading it is optional" do
      expect(lesson[:summary]).to match(/optional/i)
    end

    it "carries no exclamation point" do
      expect(described_class.learn_text.select { |key, _| key.start_with?("debugging_from_symptoms") }.values.join)
        .not_to include("!")
    end
  end
end
