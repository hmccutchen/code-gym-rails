module ExerciseAdditionsHelper
  AdditionChoice = Data.define(:key, :name, :description, :family, :borrowed)

  def addition_choices_by_family
    ExerciseSection::Families.group(addition_choices).map do |family, choices|
      [ family, choices.partition { |choice| !choice.borrowed }.flatten ]
    end
  end

  private

  def addition_choices
    ExerciseSection.offered.flat_map do |kind|
      own = AdditionChoice.new(kind.key, t("sections.#{kind.key}.name"), SectionKindGuide.for(kind.key)[:short], kind.family, false)
      [ own, *kind.addition_variants.map { |variant| variant_choice(variant, kind) } ]
    end
  end

  def variant_choice(variant, kind)
    AdditionChoice.new(variant.key, t("sections.#{variant.key}.name"), t("sections.#{variant.key}.short"),
                       variant.family, variant.family != kind.family)
  end
end
