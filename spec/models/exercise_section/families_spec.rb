require "rails_helper"

RSpec.describe ExerciseSection::Families do
  let(:families) { described_class::ALL }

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

  describe ".for_bucket" do
    it "names every family whose offered kinds record into a language bucket, in menu order" do
      expected = [ described_class::CODE_REVIEW, described_class::SYSTEM_DESIGN, described_class::ENGINEERING_JUDGMENT, described_class::IMPLEMENTATION ]

      expect(described_class.for_bucket("ruby_rails")).to eq(expected)
      expect(described_class.for_bucket("javascript")).to eq(expected)
    end

    it "names the one family of a language-independent bucket's kind" do
      expect(described_class.for_bucket("architecture")).to eq([ described_class::SYSTEM_DESIGN ])
      expect(described_class.for_bucket("debugging")).to eq([ described_class::DEBUGGING ])
    end

    it "names no family for a bucket whose kind is not offered" do
      allow(ExerciseSection::Debugging).to receive(:offered?).and_return(false)

      expect(described_class.for_bucket("debugging")).to eq([])
    end
  end

  # Families are display only, so nothing that plans, generates or grades a day may read one.
  it "is read by nothing below the controllers and views but the section registry" do
    own = isolation_scope.select { |path| path == "app/models/exercise_section.rb" || path.start_with?("app/models/exercise_section/") }
    readers = (isolation_scope - own).select { |path| Rails.root.join(path).read.match?(/\bFamilies\b|\.famil(y|ies)\b/) }
    expect(readers).to eq([])
  end

  it "has a display name for every family" do
    families.each do |family|
      expect(I18n.t("section_families.#{family}", raise: true)).to be_present
    end
    expect(I18n.t("progress.shared_families", families: "Code Review", raise: true)).to eq("Comes up in Code Review.")
  end
end
