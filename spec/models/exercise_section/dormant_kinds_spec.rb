require "rails_helper"

RSpec.describe "The System Design and Debugging kinds" do
  let(:dormant) { [ ExerciseSection::Debugging ] }
  let(:registered) { [ ExerciseSection::SystemDesign, ExerciseSection::Debugging ] }
  let(:offered_keys) { earlier_keys + %w[system_design] }
  let(:earlier_keys) do
    %w[code_review design_comparison pattern challenge architecture security_review parsons_problem
       plan_review ambiguity_hunt pseudocode_to_code]
  end

  describe "registration" do
    it "appends both kinds after every earlier kind, so stored layouts keep their order" do
      expect(ExerciseSection.keys).to eq(earlier_keys + %w[system_design debugging])
    end

    it "finds each kind by its key" do
      expect(ExerciseSection.find("system_design")).to eq(ExerciseSection::SystemDesign)
      expect(ExerciseSection.find("debugging")).to eq(ExerciseSection::Debugging)
    end

    it "offers every earlier kind and System Design, but not Debugging" do
      expect(ExerciseSection.offered.map(&:key)).to eq(offered_keys)
      dormant.each { |kind| expect(kind.offered?).to be(false) }
    end
  end

  describe "concept buckets and vocabularies" do
    it "records each kind under its own language-independent bucket" do
      %w[ruby_rails javascript mixed].each do |language|
        expect(ConceptBucket.for("system_design", language)).to eq("system_design")
        expect(ConceptBucket.for("debugging", language)).to eq("debugging")
      end
    end

    it "gives each bucket its own vocabulary, shared with no other vocabulary" do
      others = (ConceptVocabulary.languages - %w[system_design debugging]).flat_map { |bucket| ConceptVocabulary.for_language(bucket) }

      [ ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS, ConceptVocabulary::DEBUGGING_CONCEPTS ].each do |vocabulary|
        expect(vocabulary).to be_present
        expect(vocabulary & others).to be_empty
      end
      expect(ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS & ConceptVocabulary::DEBUGGING_CONCEPTS).to be_empty
      expect(ConceptBucket.vocabulary_for("system_design")).to eq(ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS)
      expect(ConceptBucket.vocabulary_for("debugging")).to eq(ConceptVocabulary::DEBUGGING_CONCEPTS)
      expect(ConceptVocabulary.language_agnostic?("system_design")).to be(true)
      expect(ConceptVocabulary.language_agnostic?("debugging")).to be(true)
    end

    it "accepts a stored concept identity in either bucket" do
      concept = ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS.first
      expect(ConceptBucket.valid_identity?(concept: concept, bucket: "system_design")).to be(true)
      expect(ConceptBucket.valid_kind_identity?(kind: "system_design", concept: concept, bucket: "system_design")).to be(true)

      clue = ConceptVocabulary::DEBUGGING_CONCEPTS.first
      expect(ConceptBucket.valid_kind_identity?(kind: "debugging", concept: clue, bucket: "debugging")).to be(true)
    end

    it "lists System Design's bucket in every learner's slice and keeps Debugging's out" do
      %w[ruby_rails javascript mixed].each do |language|
        expect(ConceptBucket.slice_for(language)).to include("system_design")
        expect(ConceptBucket.slice_for(language)).not_to include("debugging")
      end
      expect(ConceptBucket::LANGUAGE_INDEPENDENT).to include("system_design")
      expect(ConceptBucket::LANGUAGE_INDEPENDENT).not_to include("debugging")
      expect(RecognitionGuide::GROUP_KEYS).not_to include("debugging")
    end
  end

  describe "selection" do
    let(:user) { User.create!(email: "dormant-kinds@example.com") }

    it "puts System Design in the third slot and Debugging in no slot, so the planner cannot pick Debugging" do
      expect(ExerciseSection.thirds).to include(ExerciseSection::SystemDesign)
      daily = DailyKinds.for(user)
      expect(ExerciseSection.layout(daily: daily).values.flatten).not_to include(*dormant)
      expect(ExerciseSection.pickable(daily: daily)).not_to include(*dormant)
      expect(KindPreferences.for(user).offered(daily: daily)).not_to include(*dormant)
    end

    it "cannot be part of the regular pair" do
      expect(DailyKinds.pair_of(%w[debugging code_review]).map(&:key)).to match_array(DailyKinds::DEFAULT.map(&:key))
      expect(DailyKinds.problems_with(%w[debugging code_review])).to be_present
    end

    it "cannot be requested in Add" do
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                       problem_set: { "code_review" => { "question" => "q", "concept" => "memoization" } })
      %w[debugging].each do |key|
        addition = ExerciseAddition.new(daily_exercise: exercise, kind: key, request_uuid: SecureRandom.uuid,
                                        date: Date.current, draft_scope: exercise.draft_scope)
        expect(addition).not_to be_valid
        expect(addition.errors[:kind]).to be_present
      end
      expect(ExerciseAddition.available_kinds(user, exercise)).not_to include(*dormant)
    end

    it "offers no Debugging variant in Add or as a standing choice yet" do
      dormant.each do |kind|
        expect(kind.addition_variants).to be_empty
        expect(kind.standing_variants).to be_empty
        expect(kind.type_control?).to be(false)
      end
    end

    it "takes no level, lock or standing type from Setup" do
      settings = SectionKindSettings.new(section_kind_levels: { "debugging" => "senior" },
                                         locked_section_kinds: [ "debugging" ],
                                         section_kind_variants: { "debugging" => "debugging_guided" })

      expect(settings.problems.map(&:first)).to include(:section_kind_levels, :locked_section_kinds, :section_kind_variants)
      offered = SectionKindSettings.new(section_kind_levels: { "system_design" => "senior" },
                                        section_kind_variants: { "system_design" => "system_design_guided" })
      expect(offered.problems).to be_empty
    end

    it "is never a recall context, and only an offered kind is a finding host or finding artifact" do
      registered.each { |kind| expect(kind.recall_context?({ "question" => "q" })).to be(false) }
      dormant.each do |kind|
        expect(kind.finding_host?(nil, files: :single)).to be(false)
        expect(kind.finding_artifact?({ "question" => "q" })).to be(false)
      end
    end

    it "has no rung in the captured difficulty map, so plan notes and track changes do not name it" do
      rungs = KindDifficulty.new(levels: {}, locked: []).rungs(skill_level: "senior")

      expect(rungs.keys).to eq(offered_keys)
    end

    it "hosts no concept for the planner or the Progress page" do
      expect(ConceptHosts.for(user).pairs_by_kind.keys).not_to include(*dormant)
    end

    it "is missing from the Add picker" do
      helper = Object.new.extend(ExerciseAdditionsHelper)
      def helper.t(key) = key
      keys = []
      helper.each_addition_choice { |key, *| keys << key }

      expect(keys).to include(*offered_keys, "system_design_guided", "system_design_independent")
      expect(keys).not_to include("debugging")
    end

    it "is missing from the swap sheet" do
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                       problem_set: { "code_review" => { "question" => "q", "concept" => "memoization" } },
                                       plan_notes: { "daily_kinds" => %w[code_review design_comparison] })

      options = DailyKindSwap::Picker.new(user, place: 0, exercise: exercise).options.map { |option| option.kind.key }

      expect(options).to eq(offered_keys)
    end

    it "cannot be swapped into the regular pair, which refuses it as an unknown kind" do
      %w[debugging].each do |key|
        outcome = DailyKindSwap.call(user, place: 0, kind: key, version: user.section_kind_preferences_version)

        expect(outcome.reason).to eq(:unknown_kind)
        expect(DailyKindSwap.refusal(user, place: 0, kind: key)).to eq(:unknown_kind)
      end
      expect(user.daily_kind_swap_events).to be_empty
    end

    it "is left out of the review baseline export's kinds to fill" do
      require Rails.root.join("script/review_baseline_export")

      expect(ReviewBaselineExport.new(user_id: user.id).send(:kinds_to_fill)).not_to include("debugging")
    end

    it "is left out of the competency gate fixture's optional kinds" do
      expect(Rails.root.join("script/record_competency_gate_fixture.rb").read)
        .to include("OPTIONAL     = ExerciseSection.offered_keys - DEFAULT_PAIR")
    end

    it "is missing from the exercise mix ladders" do
      page = Class.new do
        def self.helper_method(*) = nil
        include ExerciseMixLadders
        public :ladder_preparation
        attr_reader :current_user

        def initialize(user) = @current_user = user
        def t(key, **) = key
      end

      expect(page.new(user).ladder_preparation[:coverage].keys).to eq(offered_keys)
    end
  end

  describe "generation-facing hooks" do
    it "defines every hook a Debugging section needs, while the kind stays unoffered" do
      kind = ExerciseSection::Debugging
      expect(kind.generation_guidance(vocabulary: [], label: "x")).to include("SYMPTOM-FIRST DEBUGGING")
      expect(kind.schema_fragment(label: "x")).to include('"debugging"')
      expect(kind.judge_variant({})).to eq(ExerciseSection::Debugging::Judgment)
      expect(kind.ships_unjudged?({})).to be(false)
      expect(kind.offered?).to be(false)
    end

    it "hosts no main-track concept on any day, since nothing plans an unoffered kind" do
      DailyPlan::CODE_REVIEW_MODES.each do |mode|
        expect(ExerciseSection::Debugging.planning_host?(mode: mode)).to be(false)
      end
    end

    it "drafts the Guided format, with a hint per stage, while the kind stays unoffered" do
      expect(ExerciseSection::Debugging.generation_guidance(vocabulary: [], label: "x", support_mode: "guided")).to include(%("hint"))
    end
  end

  describe "support variants" do
    it "names a Guided and an Independent variant for each kind" do
      expect(ExerciseSection::SystemDesign.support_variants.map(&:key)).to eq(%w[system_design_guided system_design_independent])
      expect(ExerciseSection::Debugging.support_variants.map(&:key)).to eq(%w[debugging_guided debugging_independent])
    end

    it "keeps every variant key unique across all kinds" do
      keys = ExerciseSection.all.flat_map { |kind| (kind.addition_variants + kind.standing_variants + kind.support_variants).map(&:key).uniq }

      expect(keys).to eq(keys.uniq)
      ExerciseSection.all.each do |kind|
        others = (ExerciseSection.all - [ kind ]).flat_map { |other| other.addition_variants + other.standing_variants }.map(&:key)
        expect(kind.support_variants.map(&:key) & others).to be_empty
      end
    end

    it "plans the support mode for its own kind and recognizes a section delivered in it" do
      guided = ExerciseSection::SystemDesign.support_variants.first

      expect(guided.plan_fields(roll_mode: -> { raise "no roll" }, source_for: ->(_) { raise "no source" }))
        .to eq(requested_support_modes: { "system_design" => "guided" })
      expect(guided.delivered?({ "support_mode" => "guided" })).to be(true)
      expect(guided.delivered?({ "support_mode" => "independent" })).to be(false)
      expect(guided.delivered?({})).to be(false)
      expect(guided.eligible_context?(language: "ruby_rails", rung: "junior")).to be(true)
    end
  end

  describe "readers" do
    it "names each kind for the page" do
      expect(I18n.t("sections.system_design.name")).to eq("Design from requirements")
      expect(I18n.t("sections.debugging.name")).to eq("Symptom-first debugging")
    end

    it "keeps answers for each kind as a single string per section" do
      registered.each do |kind|
        expect(kind.answered?("A design in words.")).to be(true)
        expect(kind.answered?("   ")).to be(false)
      end
    end

    it "counts a guided section as an exposure and completion but not as mastery evidence" do
      registered.each do |kind|
        expect(kind.adaptation_evidence?({ "support_mode" => "guided" })).to be(true)
        expect(kind.mastery_evidence?({ "support_mode" => "guided" })).to be(false)
        expect(kind.mastery_evidence?({ "support_mode" => "independent" })).to be(true)
        expect(kind.mastery_evidence?({})).to be(true)
      end
    end
  end
end
