require "rails_helper"

RSpec.describe ReferenceCheckPrompt do
  [ ExerciseSection::SystemDesign, ExerciseSection::PlanReview ].each do |kind|
    context kind.key do
      let(:examples) { JSON.parse(Rails.root.join("spec/fixtures/reference_check/#{kind.key}.json").read) }

      %w[keep reject].each do |verdict|
        it "sends the #{verdict} example for an independent check without revealing its expected outcome" do
          reference = examples.fetch(verdict)
          key = reference.merge("parts" => [ { "why" => "private choice" } ])
          section = examples.fetch("public_task").merge("answer_key" => key, "pitched_at" => "senior")

          request = described_class.generate(kind: kind, section: section)
          expect(JSON.parse(request.fetch(:prompt))).to eq("public_task" => examples.fetch("public_task"), "reference" => reference)
          expect(request.fetch(:system)).to include(kind.reference_check_guidance, "technical consequences", "unstated", "material", "viable alternatives")
          expect(request.fetch(:response_schema)).to eq(
            "type" => "object", "required" => [ "status" ], "additionalProperties" => false,
            "properties" => { "status" => { "type" => "string", "enum" => %w[keep reject] } }
          )
        end
      end
    end
  end

  it "checks the design and its decisions against every stated limit" do
    expect(ExerciseSection::SystemDesign.reference_check_guidance).to include("key decisions", "each functional requirement", "each constraint")
  end

  it "checks each flaw and its proposed remedy against the actual plan" do
    expect(ExerciseSection::PlanReview.reference_check_guidance).to include("each flaw", "plan excerpt", "pushback")
  end
end
