require "rails_helper"

RSpec.describe ExerciseSection::Families do
  let(:families) { ExerciseSection.families }

  it "lists the five families in menu order" do
    expect(families).to eq(%w[code_review system_design engineering_judgment implementation debugging])
    expect(described_class::ALL).to be_frozen
    expect(families).to all(be_frozen)
  end

  it "places every kind in the family the owner chose" do
    table = ExerciseSection.all.to_h { |kind| [ kind.key, kind.family ] }

    expect(table).to eq(
      "code_review" => "code_review", "security_review" => "code_review",
      "ambiguity_hunt" => "system_design", "architecture" => "system_design",
      "pattern" => "system_design", "system_design" => "system_design",
      "design_comparison" => "engineering_judgment", "plan_review" => "engineering_judgment",
      "challenge" => "implementation", "parsons_problem" => "implementation",
      "pseudocode_to_code" => "implementation",
      "debugging" => "debugging"
    )
  end

  it "gives every addition and standing variant a family from the list" do
    variants = ExerciseSection.all.flat_map { |kind| kind.addition_variants + kind.standing_variants }

    expect(variants).not_to be_empty
    variants.each { |variant| expect(families).to include(variant.family), "#{variant.key} has no listed family" }
  end

  it "keeps a variant in its kind's family, except Bug Hunt, which is Debugging" do
    ExerciseSection.all.each do |kind|
      (kind.addition_variants + kind.standing_variants).each do |variant|
        expected = variant == ExerciseSection::CodeReview::BugHunt ? ExerciseSection::Debugging.family : kind.family
        expect(variant.family).to eq(expected), "#{kind.key}/#{variant.key}"
      end
    end
    expect(ExerciseSection::CodeReview::BugHunt.family).to eq(described_class::DEBUGGING)
  end

  it "raises for a kind that names no family" do
    bare = Class.new(ExerciseSection)

    expect { bare.family }.to raise_error(NotImplementedError, /must name its family/)
  end

  describe ".group" do
    let(:item) { Struct.new(:name, :family) }

    it "groups in family order, keeps input order within a family and drops empty families" do
      a = item.new("a", "debugging")
      b = item.new("b", "code_review")
      c = item.new("c", "debugging")
      d = item.new("d", "implementation")

      expect(described_class.group([ a, b, c, d ])).to eq(
        [ [ "code_review", [ b ] ], [ "implementation", [ d ] ], [ "debugging", [ a, c ] ] ]
      )
    end

    it "returns nothing for no items" do
      expect(described_class.group([])).to eq([])
    end

    it "raises on an item whose family is not listed" do
      expect { described_class.group([ item.new("x", "testing") ]) }.to raise_error(ArgumentError, /testing/)
    end
  end

  it "has a display name for every family" do
    families.each do |family|
      expect(I18n.t("section_families.#{family}", raise: true)).to be_present
    end
    expect(I18n.t("progress.shared_families", families: "Code Review", raise: true)).to eq("Comes up in Code Review")
  end
end
