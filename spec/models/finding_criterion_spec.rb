require "rails_helper"

RSpec.describe FindingCriterion do
  let(:system_design) { ExerciseSection::SystemDesign }
  let(:lists) { [ system_design::REQUIREMENTS_FIELD, system_design::CONSTRAINTS_FIELD ] }

  describe "System Design criteria" do
    let(:criteria) { described_class.for_kind("system_design") }
    let(:plannable) { system_design.narrow_vocabulary(ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS) }

    it "gives each concept the plan can target on the kind exactly one criterion" do
      expect(criteria.map(&:concept)).to match_array(plannable)
    end

    it "anchors each criterion in the requirements or the constraints the learner was shown" do
      expect(criteria.map(&:artifact_field)).to all(be_in(lists))
    end

    it "keeps every identifier unique across kinds" do
      expect(described_class::ALL.map(&:id)).to eq(described_class::ALL.map(&:id).uniq)
    end
  end

  describe "Debugging criteria" do
    let(:debugging) { ExerciseSection::Debugging }
    let(:criteria) { described_class.for_kind("debugging") }
    let(:section) do
      { "support_mode" => "independent", "symptom" => "Checkout fails with a timeout every few minutes after the deploy.",
        "answer_key" => { "causes" => [ "The new release opens a database connection per request and never returns it." ] } }
    end

    it "gives each concept the plan can target on the kind exactly one criterion" do
      expect(criteria.map(&:concept)).to match_array(debugging.narrow_vocabulary(ConceptVocabulary::DEBUGGING_CONCEPTS))
    end

    it "anchors each criterion in the symptom the learner was shown before any stage" do
      expect(criteria.map(&:artifact_field)).to all(eq(debugging::Stages::SYMPTOM_FIELD))
    end

    it "anchors a quote from the symptom and never one from the hidden case" do
      criterion = criteria.find { |entry| entry.concept == "resource_exhaustion" }
      expect(described_class.anchored?(section, criterion, "every few minutes after the deploy")).to be(true)
      expect(described_class.anchored?(section, criterion, "never returns it")).to be(false)
      expect(described_class.anchored?(section.except("symptom"), criterion, "every few minutes after the deploy")).to be(false)
    end
  end

  describe ".anchored?" do
    let(:criterion) { described_class.for_kind("system_design").find { |entry| entry.artifact_field == system_design::CONSTRAINTS_FIELD } }
    let(:section) do
      { "support_mode" => "independent", "functional_requirements" => [ "Record each parcel scan.", "Text the customer once per scan." ],
        "constraints" => [ "The courier service may repeat a delivered event.", "Each scan must reach the customer within a minute." ] }
    end

    [
      [ "a quote inside one item", "may repeat a delivered event", true ],
      [ "a quote that runs across two items", "delivered event.\nEach scan", false ],
      [ "a quote found in two items", "The courier service", false, [ "The courier service may repeat it.", "The courier service is slow." ] ],
      [ "a quote that appears twice in one item", "the event", false, [ "Retry the event, then drop the event.", "Keep within a minute." ] ],
      [ "a list holding a non-string item", "may repeat a delivered event", false, [ "The courier service may repeat a delivered event.", 7 ] ],
      [ "a quote from another field", "Record each parcel scan", false ]
    ].each do |label, quote, anchored, constraints|
      it "answers #{anchored} for #{label}" do
        data = constraints ? section.merge("constraints" => constraints) : section
        expect(described_class.anchored?(data, criterion, quote)).to be(anchored)
      end
    end

    it "keeps a string artifact's rule for the other kinds" do
      challenge = described_class.find("mutating_caller_input", version: described_class::VERSION)
      expect(described_class.anchored?({ "question" => "Sort a copy without changing the original array." }, challenge,
        "without changing the original array")).to be(true)
    end

    it "anchors by the section's shape alone, leaving the mode to the mastery-evidence rule" do
      expect(described_class.anchored?(section.merge("support_mode" => "guided"), criterion, "may repeat a delivered event")).to be(true)
    end
  end

  describe ".artifact_text" do
    it "joins a list artifact one item per line" do
      criterion = described_class.for_kind("system_design").first
      section = { criterion.artifact_field => [ "First item.", "Second item." ] }
      expect(described_class.artifact_text(section, criterion)).to eq("First item.\nSecond item.")
    end
  end
end
