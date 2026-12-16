# Call #draft inside #with_concept: the vocabulary overrides apply only there and are put back, so nothing shipped changes.
class ForcedConceptDrafts
  KIND = ExerciseSection::DesignComparison
  GUIDANCE_PATTERN = /<!-- draft-guidance:start -->\n(.+?)\n<!-- draft-guidance:end -->/m

  # The draft guidance line sits between the draft-guidance markers in each note.
  NOTES = { "proportionality" => Rails.root.join("docs/proportionality-concept-2026-10-07.md") }.freeze

  def self.todays_plan(user, language, requested_kind: nil, requested_variant: nil)
    Time.use_zone(user.effective_time_zone) do
      DailyPlan.for(user, language: language, featured_concept: stored_featured_concept(user),
                          schedule_context: (inactive_add(requested_kind, requested_variant) if requested_kind))
    end
  end

  def self.inactive_add(requested_kind, requested_variant)
    { requested_kind: requested_kind, requested_variant: requested_variant, active: false, note: {}, replacing_id: nil, date: Date.current }
  end
  private_class_method :inactive_add

  def self.stored_featured_concept(user)
    row = FeaturedConcept.this_weeks(user)
    row.concept if row&.still_met_by?(user, Date.current)
  end

  def self.guidance_for(concept)
    path = NOTES.fetch(concept) { raise ArgumentError, "No design note for #{concept}; known: #{NOTES.keys.join(', ')}" }
    path.read[GUIDANCE_PATTERN, 1] or raise ArgumentError, "#{path} has no draft-guidance block"
  end

  # Today's plan for this user, with the one kind targeted and locked so the prompt pitches it exactly at the rung asked for.
  def self.rung_draft(user, language, rung, kind: KIND, plan: todays_plan(user, language))
    difficulty = KindDifficulty.new(levels: { kind.key => rung }, locked: [ kind.key ])
    kinds      = plan.kinds
    ladders    = GenerationLadders.for(user, difficulty.rungs_for(kinds, skill_level: user.skill_level), language,
                                       plan.code_review_mode, gotcha: plan.code_review_gotcha, featured_concept: plan.featured_concept)
    history    = user.recent_performance

    ExerciseDraft::Draft.new(user: user, skill_level: user.skill_level, language: language, problem_set: {}, plan: plan, kinds: kinds,
                             difficulty: difficulty, kind_rungs: difficulty.rungs(skill_level: user.skill_level), ladders: ladders, history: history, delivered_history: user.recent_delivered_content,
                             suggested_concepts: [], unusable_sections: [])
  end

  def initialize(concept)
    @concept = concept
    @prompt_override = prompt_override(guidance_module(self.class.guidance_for(concept)))
  end

  def with_concept
    concept = @concept
    vocabulary = ConceptVocabulary.method(:for_section)
    hosted     = KIND.method(:hosted_concepts)

    ConceptVocabulary.define_singleton_method(:for_section) do |key, language|
      list = vocabulary.call(key, language)
      key == KIND.key ? list + [ concept ] : list
    end
    KIND.define_singleton_method(:hosted_concepts) { hosted.call + [ concept ] }
    yield
  ensure
    ConceptVocabulary.define_singleton_method(:for_section, vocabulary)
    KIND.define_singleton_method(:hosted_concepts, hosted)
  end

  def draft(service, user, rung:)
    language = user.language_for_today
    service.singleton_class.prepend(@prompt_override) unless service.singleton_class.include?(@prompt_override)
    service.send(:retry_section, self.class.rung_draft(user, language, rung), KIND, @concept)
  end

  private

  # Reaches only the prompts this one service instance builds; GenerationPrompt and its modules stay untouched.
  def prompt_override(guidance)
    Module.new do
      define_method(:generation_prompt) do |*args, **kwargs|
        super(*args, **kwargs).tap { |prompt| prompt.singleton_class.prepend(guidance) }
      end
      private :generation_prompt
    end
  end

  # Goes after the last concept-group line, where a real guidance method would add its line.
  def guidance_module(line)
    Module.new do
      define_method(:domain_modeling_guidance) { "#{super()}\n#{line}" }
    end
  end
end
