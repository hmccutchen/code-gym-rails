require "rails_helper"

RSpec.describe ExerciseSection::GuidedSteps do
  let(:system_design) { ExerciseSection::SystemDesign }
  let(:written_only_config) do
    ExerciseSection::SystemDesign::Parts::CONFIG.with(noun: "plan", part_count: (2..3), choices: false,
                                                      fit_basis: "the constraints", miss_basis: "a stated constraint")
  end
  let(:written_only_kind) do
    config = written_only_config
    Class.new(ExerciseSection) do
      extend ExerciseSection::GuidedSteps::Kind

      define_singleton_method(:key) { "written_kind" }
      define_singleton_method(:guided_steps) { config }
    end
  end

  def choice_step(others: [ "A worse option." ])
    { "prompt" => "Pick one.", "best_option" => "The best option.", "other_options" => others, "why" => "It fits." }
  end

  def section(parts, synthesis: "Describe it all.")
    { "parts" => parts, "synthesis" => synthesis }
  end

  describe "System Design's settings" do
    let(:config) { ExerciseSection::SystemDesign::Parts::CONFIG }

    it "derives the option ids and the written limit from its counts" do
      expect(config.option_ids).to eq(%w[a b c])
      expect(config.max_written_length).to eq(StructuredAnswer.written_share(config.part_count.max + 1))
      expect(system_design.written_part_limit).to eq(config.max_written_length)
    end

    it "keeps the constants stored sections and specs already name" do
      parts = ExerciseSection::SystemDesign::Parts

      expect([ parts::FIELD, parts::SYNTHESIS_ID, parts::KEY_FIELD ]).to eq(%w[parts synthesis parts])
      expect(parts::OPTION_IDS).to eq(config.option_ids)
      expect(parts::MAX_WRITTEN_LENGTH).to eq(config.max_written_length)
    end

    it "keeps the judge and grading lines word for word" do
      expect(system_design.guided_judge_task).to eq(
        "Answer each step of the design, choosing an option or writing a short answer, then describe the whole design in your own words.")
      expect(system_design.guided_judge_line).to eq(
        "Each choice step must offer one option that is defensible against the stated requirements and others a reasonable " \
        "engineer might pick that fit worse. Reject as reasoning_failure if an option is obviously wrong or absurd, or if the " \
        "steps add up to the whole design so the final synthesis needs no thought.")
      expect(system_design.guided_grading_sentence).to eq(
        "In a guided section, each keyed option is the sample design's choice, not the only right answer: a different choice " \
        "is a miss only when the chosen option fails a stated requirement or constraint. The synthesis must describe the " \
        "whole design in their own words.")
    end
  end

  describe ".usable?" do
    let(:config) { ExerciseSection::SystemDesign::Parts::CONFIG }
    let(:written) { { "prompt" => "Say how it works." } }

    it "holds the step count to the kind's range" do
      expect(described_class.usable?(section([ written ] * config.part_count.min), config)).to be(true)
      expect(described_class.usable?(section([ written ] * (config.part_count.min - 1)), config)).to be(false)
      expect(described_class.usable?(section([ written ] * (config.part_count.max + 1)), config)).to be(false)
    end

    it "holds a choice step's other options to the kind's range" do
      too_many = Array.new(config.other_option_count.max + 1) { |index| "Option #{index}." }

      expect(described_class.usable?(section([ choice_step, written, written ]), config)).to be(true)
      expect(described_class.usable?(section([ choice_step(others: too_many), written, written ]), config)).to be(false)
    end

    it "holds prompts to the kind's short text bound" do
      long = { "prompt" => "x" * (config.short_text_length + 1) }

      expect(described_class.usable?(section([ written, written, long ]), config)).to be(false)
      expect(described_class.usable?(section([ written ] * 3, synthesis: " "), config)).to be(false)
    end

    it "refuses any choice step when the kind allows only written steps" do
      written_only = section([ written, written ])

      expect(described_class.usable?(written_only, written_only_config)).to be(true)
      expect(described_class.usable?(section([ choice_step, written ]), written_only_config)).to be(false)
    end
  end

  describe ".arrange!" do
    it "names options by the position the injected shuffle gives them and keys the best one" do
      raw = section([ choice_step(others: [ "First worse.", "Second worse." ]), { "prompt" => " Write it. " } ])
      keyed = described_class.arrange!(raw, ExerciseSection::SystemDesign::Parts::CONFIG, shuffle: ->(texts) { texts.reverse })

      expect(raw["parts"].first["options"].map { |option| option["text"] })
        .to eq([ "Second worse.", "First worse.", "The best option." ])
      expect(keyed).to eq("part_1" => { "best" => "c", "why" => "It fits." })
      expect(raw["parts"].drop(1)).to eq([ { "id" => "part_2", "prompt" => "Write it." },
                                           { "id" => "synthesis", "prompt" => "Describe it all." } ])
      expect(raw).not_to include("synthesis")
    end
  end

  describe "a kind with written steps only" do
    it "leaves every line about options out of its prompt text" do
      texts = [ written_only_kind.guided_generation_guidance, written_only_kind.guided_schema_fields,
                written_only_kind.guided_judge_task, written_only_kind.guided_judge_line, written_only_kind.guided_grading_sentence ]

      expect(texts.join("\n")).not_to match(/option|choice/i)
      expect(written_only_kind.guided_generation_guidance).to include("This written_kind section is GUIDED", "into 2-3 steps")
      expect(written_only_kind.guided_grading_sentence).to eq("The synthesis must describe the whole plan in their own words.")
    end

    it "names the refusal for steps on an Independent section and for unusable steps on a Guided one" do
      written = section([ { "prompt" => "A." } ] * 2)

      expect(written_only_kind.guided_parts_refusal(written, "independent")).to eq("parts_unexpected")
      expect(written_only_kind.guided_parts_refusal({ "question" => "Q" }, "independent")).to be_nil
      expect(written_only_kind.guided_parts_refusal(section([ choice_step, { "prompt" => "A." } ]), "guided")).to eq("parts_unusable")
      expect(written_only_kind.guided_parts_refusal(written, "guided")).to be_nil
    end
  end
end
