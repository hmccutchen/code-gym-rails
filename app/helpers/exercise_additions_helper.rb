module ExerciseAdditionsHelper
  def each_addition_choice
    ExerciseSection.all.each do |kind|
      yield kind.key, t("sections.#{kind.key}.name"), SectionKindGuide.for(kind.key)[:short]
      kind.addition_variants.each do |variant|
        yield variant.key, t("sections.#{variant.key}.name"), t("sections.#{variant.key}.short")
      end
    end
  end
end
