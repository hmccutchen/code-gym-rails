require "rails_helper"

RSpec.describe "The System Design and Debugging kinds" do
  let(:registered) { [ ExerciseSection::SystemDesign, ExerciseSection::Debugging ] }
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

    it "offers every registered kind" do
      expect(ExerciseSection.offered).to eq(ExerciseSection.all)
      registered.each { |kind| expect(kind.offered?).to be(true) }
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

    it "lists both buckets in every learner's slice, and each gets a recognition guide group" do
      %w[ruby_rails javascript mixed].each do |language|
        expect(ConceptBucket.slice_for(language)).to include("system_design", "debugging")
      end
      expect(ConceptBucket::LANGUAGE_INDEPENDENT).to include("system_design", "debugging")
      expect(RecognitionGuide::GROUP_KEYS).to include("system_design", "debugging")
    end
  end

  describe "selection" do
    let(:user) { User.create!(email: "offered-kinds@example.com") }
    let(:debugging) { ExerciseSection::Debugging }

    it "puts System Design in the third slot and Debugging in the fourth, so the planner can pick either" do
      expect(ExerciseSection.thirds).to include(ExerciseSection::SystemDesign)
      expect(ExerciseSection.fourths).to include(debugging)
      daily = DailyKinds.for(user)
      expect(ExerciseSection.slot_for(debugging, daily: daily)).to eq(:fourth)
      expect(ExerciseSection.pickable(daily: daily)).to include(debugging)
      expect(KindPreferences.for(user).offered(daily: daily)).to include(debugging)
    end

    it "can be part of the regular pair" do
      expect(DailyKinds.pair_of(%w[debugging code_review]).map(&:key)).to eq(%w[debugging code_review])
      expect(DailyKinds.problems_with(%w[debugging code_review])).to be_empty
    end

    it "can be requested in Add, plain or in either support mode" do
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                       problem_set: { "code_review" => { "question" => "q", "concept" => "memoization" } })
      [ nil, "debugging_guided", "debugging_independent" ].each do |variant|
        addition = ExerciseAddition.new(daily_exercise: exercise, kind: "debugging", requested_variant: variant,
                                        request_uuid: SecureRandom.uuid, date: Date.current, draft_scope: exercise.draft_scope)
        expect(addition).to be_valid, addition.errors.full_messages.inspect
      end
      expect(ExerciseAddition.available_kinds(user, exercise)).to include(debugging)
    end

    it "offers both support variants in Add and as a standing choice" do
      expect(debugging.addition_variants.map(&:key)).to eq(%w[debugging_guided debugging_independent])
      expect(debugging.standing_variants.map(&:key)).to eq(%w[debugging_guided debugging_independent])
      expect(debugging.type_control?).to be(true)
    end

    it "takes a level, lock and standing support mode from Setup" do
      settings = SectionKindSettings.new(section_kind_levels: { "debugging" => "senior" },
                                         locked_section_kinds: [ "debugging" ],
                                         section_kind_variants: { "debugging" => "debugging_guided" })

      expect(settings.problems).to be_empty
      expect(SectionKindSettings.new(section_kind_variants: { "debugging" => "system_design_guided" }).problems.map(&:first))
        .to include(:section_kind_variants)
    end

    it "is never a recall context" do
      registered.each { |kind| expect(kind.recall_context?({ "question" => "q" })).to be(false) }
    end

    it "has a rung in the captured difficulty map" do
      rungs = KindDifficulty.new(levels: {}, locked: []).rungs(skill_level: "senior")

      expect(rungs.keys).to eq(ExerciseSection.keys)
      expect(rungs["debugging"]).to eq("senior")
    end

    it "hosts its own bucket's concepts for the planner and the Progress page" do
      expect(ConceptHosts.for(user).pairs_by_kind.keys).to include(debugging)
    end

    it "is in the Add picker in both support modes" do
      helper = Object.new.extend(ExerciseAdditionsHelper)
      def helper.t(key) = key
      keys = []
      helper.each_addition_choice { |key, *| keys << key }

      expect(keys).to include(*earlier_keys, "system_design_guided", "system_design_independent",
                              "debugging_guided", "debugging_independent")
    end

    it "is in the swap sheet" do
      exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current,
                                       problem_set: { "code_review" => { "question" => "q", "concept" => "memoization" } },
                                       plan_notes: { "daily_kinds" => %w[code_review design_comparison] })

      options = DailyKindSwap::Picker.new(user, place: 0, exercise: exercise).options.map { |option| option.kind.key }

      expect(options).to eq(ExerciseSection.keys)
    end

    it "can be swapped into the regular pair" do
      expect(DailyKindSwap.refusal(user, place: 0, kind: "debugging")).to be_nil
    end

    it "is among the review baseline export's kinds to fill" do
      require Rails.root.join("script/review_baseline_export")

      expect(ReviewBaselineExport.new(user_id: user.id).send(:kinds_to_fill)).to include("debugging")
    end

    it "is in the exercise mix ladders" do
      page = Class.new do
        def self.helper_method(*) = nil
        include ExerciseMixLadders
        public :ladder_preparation
        attr_reader :current_user

        def initialize(user) = @current_user = user
        def t(key, **) = key
      end

      expect(page.new(user).ladder_preparation[:coverage].keys).to eq(ExerciseSection.keys)
    end
  end

  describe "generation-facing hooks" do
    it "defines every hook a Debugging section needs" do
      kind = ExerciseSection::Debugging
      expect(kind.generation_guidance(vocabulary: [], label: "x")).to include("SYMPTOM-FIRST DEBUGGING")
      expect(kind.schema_fragment(label: "x")).to include('"debugging"')
      expect(kind.judge_variant({})).to eq(ExerciseSection::Debugging::Judgment)
      expect(kind.ships_unjudged?({})).to be(false)
    end

    it "hosts a main-track concept on every day, as a fourth kind" do
      DailyPlan::CODE_REVIEW_MODES.each do |mode|
        expect(ExerciseSection::Debugging.planning_host?(mode: mode)).to be(true)
      end
      expect(ExerciseSection::Debugging.fourth?).to be(true)
    end

    it "drafts the Guided format, with a hint per stage" do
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
