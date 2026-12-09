module ExerciseAdditionsHelper
  def each_addition_choice
    ExerciseSection.all.each do |kind|
      yield kind.key, t("sections.#{kind.key}.name"), SectionKindGuide.for(kind.key)[:short]
      if kind == ExerciseSection::CodeReview
        yield ExerciseSection::CodeReview::PrReview::VALUE, t("sections.pr_review.name"), t("sections.pr_review.short")
      end
    end
  end
end
