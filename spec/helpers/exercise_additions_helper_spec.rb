require "rails_helper"

RSpec.describe ExerciseAdditionsHelper, type: :helper do
  describe "#addition_choices_by_family" do
    let(:grouped) { helper.addition_choices_by_family }
    let(:keys_by_family) { grouped.to_h { |family, choices| [ family, choices.map(&:key) ] } }

    it "lists the families in menu order" do
      expect(grouped.map(&:first)).to eq(ExerciseSection::Families::ALL)
    end

    it "offers every kind and Add variant once, under its own family" do
      expected = ExerciseSection.offered.flat_map { |kind| [ kind, *kind.addition_variants ] }

      placed = grouped.flat_map { |family, choices| choices.map { |choice| [ choice.key, family ] } }

      expect(placed).to match_array(expected.map { |item| [ item.key, item.family ] })
    end

    it "puts Bug Hunt after Symptom-first debugging and its two modes" do
      expect(keys_by_family.fetch(ExerciseSection::Families::DEBUGGING))
        .to eq(%w[debugging debugging_guided debugging_independent bug_hunt])
    end

    it "follows Pattern and Architecture each with its own two modes" do
      keys = keys_by_family.fetch(ExerciseSection::Families::SYSTEM_DESIGN)

      expect(keys.each_cons(3)).to include(%w[pattern pattern_guided pattern_independent],
                                           %w[architecture architecture_guided architecture_independent])
    end

    it "keeps each kind ahead of its own variants" do
      expect(keys_by_family.fetch(ExerciseSection::Families::CODE_REVIEW).first).to eq("code_review")
      expect(keys_by_family.fetch(ExerciseSection::Families::CODE_REVIEW)).not_to include("bug_hunt")
    end

    it "names each choice and describes it" do
      bug_hunt = grouped.flat_map(&:last).find { |choice| choice.key == "bug_hunt" }

      expect(bug_hunt.name).to eq(I18n.t("sections.bug_hunt.name"))
      expect(bug_hunt.description).to eq(I18n.t("sections.bug_hunt.short"))
    end
  end
end
