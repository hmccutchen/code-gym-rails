require "rails_helper"

RSpec.describe ExerciseSection do
  describe ".difficulty_definition" do
    {
      "code_review" => [ "visible local issue", "trace the code", "stated constraint", "system-wide costs" ],
      "pattern" => [ "named pattern", "application and interface must be worked out", "interacting constraint", "costs of the boundary" ],
      "challenge" => [ "direct implementation", "derive the steps", "interacting requirements", "system-wide costs" ],
      "architecture" => [ "explicit tradeoffs", "infer the tradeoffs", "constraints interact", "costs on both sides" ],
      "security_review" => [ "visible path from input to unsafe use", "trace the input", "stated deployment constraint", "system-wide mitigation costs" ],
      "parsons_problem" => [ "direct data dependencies", "trace state", "interacting dependencies", "system-wide constraint" ],
      "plan_review" => [ "plainly visible", "connect each proposed step", "interacting constraint", "system-wide consequences" ],
      "ambiguity_hunt" => [ "concrete missing behavior", "trace the request", "interacting requirements", "system-wide consequences" ],
      "pseudocode_to_code" => [ "direct decomposition", "derive the decomposition", "interacting requirements", "system-wide costs" ]
    }.each do |key, distinctions|
      it "makes #{key}'s adjacent levels concrete without replacing the shared standard" do
        KindDifficulty::LEVELS.zip(distinctions).each do |rung, distinction|
          definition = described_class.for(key).difficulty_definition(rung: rung)

          expect(definition.standard).to eq(KindDifficulty::LEVEL_DEFINITIONS.fetch(rung))
          expect(definition.expectation).to include(distinction)
        end
      end
    end

    it "uses the existing design comparison facts rather than a parallel definition" do
      KindDifficulty::LEVELS.each do |rung|
        definition = ExerciseSection::DesignComparison.difficulty_definition(rung: rung)

        expect(definition.expectation).to eq(ExerciseSection::DesignComparison::RUNG_GUIDANCE.fetch(rung))
      end
    end

    it "assigns decomposition to the engineer rather than asking generation to supply a plan" do
      KindDifficulty::LEVELS.each do |rung|
        definition = ExerciseSection::PseudocodeToCode.difficulty_definition(rung: rung)

        expect(definition.expectation).to start_with("The engineer ")
        expect(definition.expectation).not_to include("Write your own plan")
      end
    end

    it "uses the same bounded bug-hunt definition from a generation mode or a stored purpose, including principal" do
      kind = ExerciseSection::CodeReview
      KindDifficulty::LEVELS.each do |rung|
        generated = kind.difficulty_definition(rung: rung, mode: :bug_hunt)
        stored = kind.difficulty_definition(rung: rung, section: { "purpose" => "Sum all prices." })

        expect(generated).to eq(stored)
        expect(generated.expectation).to eq(kind::BugHunt::Prompt.expectation(rung))
        expect(generated.to_s).not_to include("system scale", "system-wide costs")
      end
      expect(kind.difficulty_definition(rung: "principal_engineer", mode: :bug_hunt))
        .to eq(kind.difficulty_definition(rung: "senior", mode: :bug_hunt))
    end

    it "keeps ordinary code review independent of artifact shape and tolerates historical sections without a purpose" do
      kind = ExerciseSection::CodeReview
      expected = kind.difficulty_definition(rung: "senior")

      [ nil, {}, { "snippet" => "Order.all" }, { "file_1_path" => "order.rb", "file_1_code" => "Order.all" } ].each do |section|
        expect(kind.difficulty_definition(rung: "senior", section: section)).to eq(expected)
      end
      %i[application_code test_file schema_review].each do |mode|
        expect(kind.difficulty_definition(rung: "senior", mode: mode)).to eq(expected)
      end
    end
  end

  it "requires mastery evidence to imply adaptation evidence for every kind and supported code-review mode" do
    DailyPlan::CODE_REVIEW_MODES.each do |mode|
      section = ExerciseSection::CodeReview::BugHunt.mode?(mode) ? { "purpose" => "Find a trap." } : {}
      described_class.all.each do |kind|
        next unless kind.mastery_evidence?(section)

        expect(kind.adaptation_evidence?(section)).to be(true), "#{kind.key} on #{mode} needs an own-session ordering decision"
      end
    end
  end

  it "never counts a guided code review as mastery evidence" do
    expect(ExerciseSection::CodeReview.mastery_evidence?({ "snippet" => "x", "support_mode" => "guided" })).to be(false)
  end

  it "never counts a guided section as mastery evidence, for every kind, whichever class answers the hook" do
    guided = { "snippet" => "x", "file_1_path" => "order.rb", "file_1_code" => "Order.all", "support_mode" => "guided" }

    counted = described_class.all.select { |kind| kind.mastery_evidence?(guided) }

    expect(counted.map(&:key)).to eq([])
  end

  it "starts Guided at junior only, for each kind with support modes" do
    with_modes = described_class.all.select { |kind| kind.support_variants.any? }

    expect(with_modes.map(&:key)).to eq(%w[code_review pattern architecture system_design debugging])
    with_modes.each do |kind|
      guided = KindDifficulty::LEVELS.select { |rung| kind.default_support_mode(rung) == ExerciseSection::SupportModes::GUIDED }
      expect(guided).to eq(%w[junior]), kind.key
    end
  end

  it "says a kind fixes its rating exactly when it overrides the fixed_rating hook" do
    described_class.all.each do |kind|
      expect(kind.rating_fixed?).to eq(kind.method(:fixed_rating).owner != described_class.singleton_class), kind.key
    end
  end

  it "names only code fields that appear in each kind's schema, since any other name would go unformatted silently" do
    described_class.offered.each do |kind|
      fragments = [ 1..1, 2..3 ].map { |file_range| kind.schema_fragment(label: "Ruby", file_range: file_range) }.join

      kind.code_fields.each do |field|
        expect(fragments).to include(%("#{field}")), "#{kind.key}: #{field}"
      end
    end
  end

  describe "the stage hooks, per kind" do
    def sample(kind)
      section = FakeService::EXERCISE_PROBLEM_SET.fetch(kind.key) { FakeService::Debugging::DUPLICATE_CHARGE }.deep_dup
      ExerciseSection.all_answer_key_fields.each { |field| section[field] ||= "SENTINEL-KEY" }
      section
    end

    described_class.all.each do |kind|
      it "#{kind.key}: shows no answer-key field through .visible, before or after a stage opens" do
        [ 1, 2 ].each do |through|
          expect(kind.visible(sample(kind), through: through).keys & described_class.all_answer_key_fields).to eq([])
        end
      end

      it "#{kind.key}: raises on a .visible keyword it does not name" do
        expect { kind.visible(sample(kind), through: 1, anwser: nil) }.to raise_error(ArgumentError, /anwser/)
      end

      next if kind == ExerciseSection::Debugging

      it "#{kind.key}: has one stage, opens stage 1 and is not staged, whatever is frozen" do
        expect(kind.stage_count(sample(kind))).to eq(1)
        expect(kind.staged?(sample(kind))).to be(false)
        [ 0, 1, 3 ].each { |frozen| expect(kind.open_stage(sample(kind), frozen)).to eq(1) }
      end
    end

    it "debugging: opens the stage after the frozen ones and is staged" do
      kind = ExerciseSection::Debugging
      expect(kind.staged?(sample(kind))).to be(true)
      expect(kind.open_stage(sample(kind), 1)).to eq(2)
    end
  end

  describe ".duck_concept_examples?" do
    it "defaults to false for the base kind and new subclasses" do
      expect(described_class.duck_concept_examples?).to be(false)
      expect(Class.new(described_class).duck_concept_examples?).to be(false)
    end

    it "opts in only the Pattern kind" do
      expect(described_class.all.select(&:duck_concept_examples?)).to eq([ ExerciseSection::Pattern ])
    end
  end

  describe ".keys" do
    it "lists every section kind in the order the app has always enumerated them" do
      expect(described_class.keys).to eq(%w[
        code_review design_comparison pattern challenge architecture security_review parsons_problem
        plan_review ambiguity_hunt pseudocode_to_code system_design debugging
      ])
    end
  end

  describe ".key" do
    it "derives each kind's key once and hands back the same frozen string, since every answer check looks kinds up by it" do
      described_class.all.each do |kind|
        expect(kind.key).to equal(kind.key)
        expect(kind.key).to be_frozen
      end
    end
  end

  describe ".find" do
    it "resolves a key to its section kind" do
      expect(described_class.find("architecture")).to eq(ExerciseSection::Architecture)
      expect(described_class.find(:security_review)).to eq(ExerciseSection::SecurityReview)
    end

    it "returns nil rather than raising for a key outside the closed set, which a provider's payload can carry" do
      expect(described_class.find("bogus")).to be_nil
    end
  end

  describe ".thirds" do
    it "lists the third-slot kinds in the resolution precedence order active_section_keys relies on" do
      expect(described_class.thirds.map(&:key)).to eq(%w[architecture security_review challenge parsons_problem system_design])
    end
  end

  describe ".fourths" do
    it "lists the fourth-slot kinds in resolution precedence order" do
      expect(described_class.fourths).to eq([
        ExerciseSection::PlanReview, ExerciseSection::AmbiguityHunt, ExerciseSection::PseudocodeToCode, ExerciseSection::Debugging
      ])
    end

    it "marks only the fourth-slot kinds as fourth?" do
      expect(described_class.find("code_review").fourth?).to be(false)
      expect(described_class.find("challenge").fourth?).to be(false)
      expect(described_class.find("plan_review").fourth?).to be(true)
      expect(described_class.find("ambiguity_hunt").fourth?).to be(true)
      expect(described_class.find("pseudocode_to_code").fourth?).to be(true)
      expect(described_class.find("debugging").fourth?).to be(true)
    end

    it "keeps plan_review winning a payload that holds more than one fourth key" do
      set = { "ambiguity_hunt" => { "q" => "?" }, "pseudocode_to_code" => { "q" => "?" },
              "plan_review" => { "q" => "?" } }

      expect(described_class.resolved_key(set, described_class.fourths)).to eq("plan_review")
    end
  end

  describe ".vocabulary_key" do
    it "sends architecture to the language-independent vocabulary" do
      expect(described_class.find("architecture").vocabulary_key).to eq(:architecture)
    end

    it "restricts security_review to the security subset" do
      expect(described_class.find("security_review").vocabulary_key).to eq(:security_concepts)
    end

    it "sends every other kind to the day's full language vocabulary" do
      %w[code_review pattern challenge parsons_problem].each do |key|
        expect(described_class.find(key).vocabulary_key).to eq(:concepts)
      end
    end

    it "sends plan_review to its own vocabulary" do
      expect(described_class.find("plan_review").vocabulary_key).to eq(:plan_review)
    end

    it "sends ambiguity_hunt to its own vocabulary" do
      expect(described_class.find("ambiguity_hunt").vocabulary_key).to eq(:ambiguity_hunt)
    end
  end

  describe ".glossary_shown_before_submission?" do
    it "is false for plan_review, ambiguity_hunt and debugging, whose hidden answers are the kind of gap a definition names" do
      expect(ExerciseSection::PlanReview.glossary_shown_before_submission?).to be(false)
      expect(ExerciseSection::AmbiguityHunt.glossary_shown_before_submission?).to be(false)
      expect(ExerciseSection::Debugging.glossary_shown_before_submission?).to be(false)
    end

    it "is true for every other kind" do
      (ExerciseSection.all - [ ExerciseSection::PlanReview, ExerciseSection::AmbiguityHunt, ExerciseSection::Debugging ]).each do |kind|
        expect(kind.glossary_shown_before_submission?).to be(true), "#{kind} withheld its glossary unexpectedly"
      end
    end

    it "is a recorded decision, with the concept's, for every kind with an answer key, so a new keyed kind shows neither by default" do
      decided = {
        ExerciseSection::PlanReview => { glossary: false, concept: false },
        ExerciseSection::AmbiguityHunt => { glossary: false, concept: false },
        ExerciseSection::PseudocodeToCode => { glossary: true, concept: true },
        ExerciseSection::CodeReview => { glossary: true, concept: true },
        ExerciseSection::SecurityReview => { glossary: true, concept: true },
        ExerciseSection::DesignComparison => { glossary: true, concept: true },
        ExerciseSection::SystemDesign => { glossary: true, concept: true },
        ExerciseSection::Pattern => { glossary: true, concept: true },
        ExerciseSection::Debugging => { glossary: false, concept: false }
      }

      expect(ExerciseSection.all.select { |kind| kind.answer_key_fields.any? }).to match_array(decided.keys)
      decided.each do |kind, shown|
        expect(kind.glossary_shown_before_submission?).to be(shown[:glossary]), "#{kind.name} glossary"
        expect(kind.concept_shown_before_submission?({})).to be(shown[:concept]), "#{kind.name} concept"
      end
    end
  end

  describe ".concept_shown_before_submission?" do
    it "is false for plan_review, ambiguity_hunt and debugging, whose concept is the category of the hidden gap or the cause" do
      expect(ExerciseSection::PlanReview.concept_shown_before_submission?({})).to be(false)
      expect(ExerciseSection::AmbiguityHunt.concept_shown_before_submission?({})).to be(false)
      expect(ExerciseSection::Debugging.concept_shown_before_submission?({})).to be(false)
    end
  end

  describe ".concept_hidden_in_plan?" do
    it "is true for plan_review, ambiguity_hunt and debugging in any mode, whose concept names the hidden gap or the cause" do
      [ ExerciseSection::PlanReview, ExerciseSection::AmbiguityHunt, ExerciseSection::Debugging ].each do |kind|
        expect(kind.concept_hidden_in_plan?(mode: nil)).to be(true), kind.name
        expect(kind.concept_hidden_in_plan?(mode: :bug_hunt)).to be(true), kind.name
      end
    end

    it "is false for every other kind except code_review on a bug_hunt day" do
      hiding = [ ExerciseSection::PlanReview, ExerciseSection::AmbiguityHunt, ExerciseSection::CodeReview, ExerciseSection::Debugging ]
      (ExerciseSection.all - hiding).each do |kind|
        expect(kind.concept_hidden_in_plan?(mode: :bug_hunt)).to be(false), kind.name
      end
    end

    it "agrees with what the page withholds, for every kind on every day mode: a kind hides its concept in the plan when it hides it from a section" do
      DailyPlan::CODE_REVIEW_MODES.each do |mode|
        section = mode == ExerciseSection::CodeReview::BugHunt::MODE ? { "purpose" => "Sum the prices." } : {}

        ExerciseSection.all.each do |kind|
          expect(kind.concept_hidden_in_plan?(mode: mode)).to eq(!kind.concept_shown_before_submission?(section)), "#{kind.name} on #{mode}"
        end
      end
    end
  end

  describe ".excluded_vocabulary_keys" do
    it "withholds nothing from any kind but parsons_problem" do
      (ExerciseSection.all - [ ExerciseSection::ParsonsProblem ]).each do |kind|
        expect(kind.excluded_vocabulary_keys).to eq([]), "#{kind} withheld a group unexpectedly"
      end
    end

    it "withholds the seven non-sequential groups from parsons_problem, whose positional diff cannot grade them" do
      expect(ExerciseSection::ParsonsProblem.excluded_vocabulary_keys)
        .to eq([ :data_modeling, :domain_modeling, :meta_skill, :code_smell, :oo_design, :module_design,
                 :silent_correctness ])
    end
  end

  describe ".improved_code?" do
    it "excludes architecture, whose review has no single corrected form" do
      expect(described_class.find("architecture").improved_code?).to be(false)
    end

    it "excludes parsons_problem, whose correct order is already the answer" do
      expect(described_class.find("parsons_problem").improved_code?).to be(false)
    end

    it "excludes ambiguity_hunt, which has no corrected form" do
      expect(described_class.find("ambiguity_hunt").improved_code?).to be(false)
    end

    it "allows plan_review to carry a revised plan" do
      expect(described_class.find("plan_review").improved_code?).to be(true)
    end

    it "allows every other kind to carry corrected code" do
      %w[code_review pattern challenge security_review].each do |key|
        expect(described_class.find(key).improved_code?).to be(true)
      end
    end
  end

  describe ".translated_before_grading?" do
    it "is true for pseudocode_to_code, whose grade is about the code its plan produced" do
      expect(described_class.find("pseudocode_to_code").translated_before_grading?).to be(true)
    end

    it "is false for every other kind, whose answer is graded as written" do
      (described_class.keys - [ "pseudocode_to_code" ]).each do |key|
        expect(described_class.find(key).translated_before_grading?).to be(false)
      end
    end
  end

  describe ".miss_reason" do
    it "is nil for every kind that does not opt in, so shared code never branches on kind" do
      (described_class.keys - %w[challenge architecture pattern ambiguity_hunt pseudocode_to_code]).each do |key|
        expect(described_class.find(key).miss_reason).to be_nil, key
      end
    end

    it "gives each opted-in kind's own reason" do
      expect(described_class::Challenge.miss_reason).to eq(
        "an input or call that the code as written would likely handle wrongly, or the requirement the question states that it leaves unmet, " \
        "traced from the question and their code")
      expect(described_class::Architecture.miss_reason).to eq(
        "which constraint the scenario states that the decision or its reasoning leaves unaddressed, and what could happen to this system because of it. " \
        "There is no single correct option, so never give 'it didn't pick option X' as the reason")
      expect(described_class::Pattern.miss_reason).to eq(
        "which caller, change or case the stated problem describes that the structure as written would break. " \
        "Never give 'it isn't the named pattern' as the reason")
      expect(described_class::AmbiguityHunt.miss_reason).to eq(
        "what a team would likely build wrong if nobody asked, described in this request's terms. " \
        "Give this reason only for a planted ambiguity they missed")
      expect(described_class::PseudocodeToCode.miss_reason).to eq(
        "an input or case that the plan, followed literally, would handle wrongly, or a requirement the problem statement states that the plan misses. " \
        "Attribute it to the plan, never to the translated code's syntax")
    end
  end

  describe ".improved_code_instruction" do
    def instruction(key, answered:, section: {}) = described_class.find(key).improved_code_instruction(section: section, answered: answered)

    it "asks every kind with no improved code for an empty string, answered or not, so a prompt never asks for code the page hides" do
      described_class.all.reject(&:improved_code?).map(&:key).each do |key|
        [ true, false ].each { |answered| expect(instruction(key, answered: answered)).to eq("must be an empty string for this section"), key }
      end
    end

    it "names the label for a kind with no instruction of its own" do
      %w[challenge security_review].each do |key|
        expect(instruction(key, answered: true)).to eq("the improved code for this section"), key
      end
    end

    it "asks pattern for the refactored structure, answered or not" do
      [ true, false ].each { |answered| expect(instruction("pattern", answered: answered)).to include("refactored structure") }
      expect(instruction("pattern", answered: false)).not_to include("what they missed")
      expect(instruction("pattern", answered: false).scan("calls for").size).to eq(1)
    end

    it "asks plan_review for a revised plan, answered or not" do
      [ true, false ].each { |answered| expect(instruction("plan_review", answered: answered)).to include("revised version of the plan") }
      expect(instruction("plan_review", answered: false)).not_to match(/what they missed|planted/)
    end

    it "asks pseudocode_to_code for their corrected plan only when they wrote one" do
      expect(instruction("pseudocode_to_code", answered: true)).to include("smallest change to their approach")
      expect(instruction("pseudocode_to_code", answered: false)).not_to match(/their|they missed/)
    end

    it "asks a multi-file code review for a File: line above each changed file's part, answered or not" do
      files = { "file_1_path" => "app/models/order.rb", "file_1_code" => "a = 1", "file_1_changed_lines" => [ 1 ],
                "file_2_path" => "app/models/item.rb", "file_2_code" => "b = 2", "file_2_changed_lines" => [] }

      [ true, false ].each do |answered|
        expect(instruction("code_review", answered: answered, section: files)).to include(%("File: <path>"))
      end
      expect(instruction("code_review", answered: true, section: { "snippet" => "a = 1" })).to eq("the improved code for this section")
    end

    it "is the one place a kind states its improved_code rule, so no grading note repeats one" do
      described_class.all.each do |kind|
        expect(kind.grading_note(section: { "blocks" => %w[a b] }, answer: "order:0,1"))
          .not_to match(/improved[ _]code|revised (version of the )?plan|refactored structure|corrected plan/i), kind.key
      end
    end
  end

  describe ".improved_code_label / .improved_code_prose?" do
    it "describes plan_review's improvement as a revised plan rendered as prose" do
      kind = described_class.find("plan_review")
      expect(kind.improved_code_label).to eq("Revised plan")
      expect(kind.improved_code_prose?).to be(true)
    end

    it "leaves every code-bearing kind as syntax-highlighted improved code" do
      %w[code_review pattern challenge security_review].each do |key|
        kind = described_class.find(key)
        expect(kind.improved_code_label).to eq("Improved code")
        expect(kind.improved_code_prose?).to be(false)
      end
    end
  end

  describe ".for" do
    it "resolves a known key to its kind" do
      expect(described_class.for("plan_review")).to eq(ExerciseSection::PlanReview)
    end

    it "falls back to the base class's defaults for an unrecognized key, so views never guard a nil" do
      expect(described_class.for("invented_by_a_provider").improved_code_label).to eq("Improved code")
      expect(described_class.for("invented_by_a_provider").improved_code_prose?).to be(false)
    end
  end

  describe ".diagrammable?" do
    it "marks the kinds whose scenario carries a structure worth diagramming" do
      expect(described_class.find("code_review").diagrammable?).to be(true)
      expect(described_class.find("pattern").diagrammable?).to be(true)
      expect(described_class.find("challenge").diagrammable?).to be(true)
    end

    it "excludes the kinds where a diagram would narrow the search or be the answer" do
      expect(described_class.find("security_review").diagrammable?).to be(false)
      expect(described_class.find("parsons_problem").diagrammable?).to be(false)
      expect(described_class.find("architecture").diagrammable?).to be(false)
    end

    it "excludes plan_review and ambiguity_hunt, where a diagram would restate prose or hint at the answer" do
      expect(described_class.find("plan_review").diagrammable?).to be(false)
      expect(described_class.find("ambiguity_hunt").diagrammable?).to be(false)
    end
  end

  describe ExerciseSection::ParsonsProblem do
    describe ".parse_order" do
      it "parses the order: prefix into 0-based integer ids" do
        expect(ExerciseSection::ParsonsProblem.parse_order("order:2,0,4,1,3")).to eq([ 2, 0, 4, 1, 3 ])
      end

      it "returns an empty array for a blank answer" do
        expect(ExerciseSection::ParsonsProblem.parse_order("")).to eq([])
        expect(ExerciseSection::ParsonsProblem.parse_order(nil)).to eq([])
      end

      it "returns an empty array for a malformed answer missing the prefix" do
        expect(ExerciseSection::ParsonsProblem.parse_order("2,0,4,1,3")).to eq([])
      end

      it "drops non-integer segments rather than raising" do
        expect(ExerciseSection::ParsonsProblem.parse_order("order:2,x,4")).to eq([ 2, 4 ])
      end
    end

    describe ".grade" do
      it "rates an exact match as strong with zero mismatches" do
        expect(ExerciseSection::ParsonsProblem.grade([ 0, 1, 2, 3, 4 ], 5)).to eq(mismatches: 0, rating: "strong")
      end

      it "rates a single adjacent swap (2 mismatches) as solid" do
        expect(ExerciseSection::ParsonsProblem.grade([ 1, 0, 2, 3, 4 ], 5)).to eq(mismatches: 2, rating: "solid")
      end

      it "rates a 3-cycle (3 mismatches, within half of 6) as developing" do
        expect(ExerciseSection::ParsonsProblem.grade([ 1, 2, 0, 3, 4, 5 ], 6)).to eq(mismatches: 3, rating: "developing")
      end

      it "rates more than half the blocks misplaced as beginner" do
        # A 5-element reversal leaves the middle block in place, so 4 of 5 move.
        expect(ExerciseSection::ParsonsProblem.grade([ 4, 3, 2, 1, 0 ], 5)).to eq(mismatches: 4, rating: "beginner")
      end

      it "treats a fully blank/skipped submission as fully mismatched" do
        expect(ExerciseSection::ParsonsProblem.grade([], 5)).to eq(mismatches: 5, rating: "beginner")
      end

      it "treats a short submission as fully mismatched rather than partially correct, so padding earns no credit" do
        expect(ExerciseSection::ParsonsProblem.grade([ 0, 1 ], 5)).to eq(mismatches: 5, rating: "beginner")
      end

      it "refuses a correct permutation carrying extra ids instead of scoring it perfect" do
        expect(ExerciseSection::ParsonsProblem.grade([ 0, 1, 2, 3, 4, 999 ], 5))
          .to eq(mismatches: 5, rating: "beginner")
      end

      it "refuses an out-of-range id even at the right length" do
        expect(ExerciseSection::ParsonsProblem.grade([ 0, 1, 2, 3, 99 ], 5))
          .to eq(mismatches: 5, rating: "beginner")
      end
    end

    describe ".submitted_order" do
      it "reads a complete permutation out of a stored answer" do
        expect(ExerciseSection::ParsonsProblem.submitted_order("order:2,0,1", 3)).to eq([ 2, 0, 1 ])
      end

      it "rejects a correct permutation with extra ids appended, which parse_order alone reads as perfect" do
        expect(ExerciseSection::ParsonsProblem.submitted_order("order:0,1,2,999", 3)).to eq([])
      end

      it "rejects a missing or prefix-less answer" do
        expect(ExerciseSection::ParsonsProblem.submitted_order(nil, 3)).to eq([])
        expect(ExerciseSection::ParsonsProblem.submitted_order("0,1,2", 3)).to eq([])
      end
    end

    describe ".normalize_order" do
      it "accepts a complete permutation" do
        expect(ExerciseSection::ParsonsProblem.normalize_order([ 2, 0, 1 ], 3)).to eq([ 2, 0, 1 ])
      end

      it "rejects duplicate ids" do
        expect(ExerciseSection::ParsonsProblem.normalize_order([ 0, 0, 0 ], 3)).to eq([])
      end

      it "rejects negative ids, which would otherwise wrap around the block list" do
        expect(ExerciseSection::ParsonsProblem.normalize_order([ -1, 0, 1 ], 3)).to eq([])
      end

      it "rejects ids past the end of the block list" do
        expect(ExerciseSection::ParsonsProblem.normalize_order([ 0, 1, 9 ], 3)).to eq([])
      end

      it "rejects an incomplete order" do
        expect(ExerciseSection::ParsonsProblem.normalize_order([ 0, 1 ], 3)).to eq([])
      end
    end

    describe ".initial_order" do
      it "prefers the learner's saved order" do
        order = ExerciseSection::ParsonsProblem.initial_order(
          answer: "order:2,0,1", display_order: [ 1, 2, 0 ], block_count: 3
        )
        expect(order).to eq([ 2, 0, 1 ])
      end

      it "falls back to the generated scramble when the saved order is corrupted" do
        order = ExerciseSection::ParsonsProblem.initial_order(
          answer: "order:0,0,0", display_order: [ 1, 2, 0 ], block_count: 3
        )
        expect(order).to eq([ 1, 2, 0 ])
      end

      it "falls back to the stored order when neither candidate is a full permutation" do
        order = ExerciseSection::ParsonsProblem.initial_order(
          answer: "order:9,9", display_order: [ 0, 1 ], block_count: 3
        )
        expect(order).to eq([ 0, 1, 2 ])
      end
    end

    describe ".valid_id?" do
      it "accepts only in-range integers" do
        expect(ExerciseSection::ParsonsProblem.valid_id?(0, 3)).to be true
        expect(ExerciseSection::ParsonsProblem.valid_id?(2, 3)).to be true
      end

      it "rejects nil, negative, and out-of-range ids" do
        expect(ExerciseSection::ParsonsProblem.valid_id?(nil, 3)).to be false
        expect(ExerciseSection::ParsonsProblem.valid_id?(-1, 3)).to be false
        expect(ExerciseSection::ParsonsProblem.valid_id?(3, 3)).to be false
      end
    end
  end

  describe "answer scaffolds" do
    it "scaffolds pattern, architecture, and plan_review" do
      expect(ExerciseSection.all.select(&:scaffolded?))
        .to contain_exactly(ExerciseSection::Pattern, ExerciseSection::Architecture, ExerciseSection::PlanReview)
    end

    describe ".scaffold_labels" do
      it "prefers the labels the generator wrote for this problem" do
        data = { "answer_scaffold" => [ "Which cache, and why:", "How you'd invalidate it:" ] }
        expect(ExerciseSection::Architecture.scaffold_labels(data))
          .to eq([ "Which cache, and why:", "How you'd invalidate it:" ])
      end

      it "falls back to the kind's default when the problem carries none, as every pre-scaffold row does" do
        expect(ExerciseSection::Architecture.scaffold_labels({ "question" => "q" }))
          .to eq(ExerciseSection::Architecture::DEFAULT_SCAFFOLD)
        expect(ExerciseSection::Pattern.scaffold_labels(nil))
          .to eq(ExerciseSection::Pattern::DEFAULT_SCAFFOLD)
      end

      it "falls back when the provider returns an unusable shape" do
        [ "not an array", [], [ "", "   " ], [ nil ], 42 ].each do |bad|
          expect(ExerciseSection::Pattern.scaffold_labels({ "answer_scaffold" => bad }))
            .to eq(ExerciseSection::Pattern::DEFAULT_SCAFFOLD)
        end
      end

      it "never scaffolds an unscaffolded kind, even if a scaffold is present" do
        expect(ExerciseSection::CodeReview.scaffold_labels({ "answer_scaffold" => [ "Nope:" ] })).to eq([])
      end
    end

    describe ".normalize_scaffold" do
      it "strips labels and drops blanks" do
        expect(ExerciseSection::Pattern.normalize_scaffold([ "  A:  ", "", nil, "B:" ])).to eq([ "A:", "B:" ])
      end

      it "drops non-string elements rather than stringifying them into text that reads as a real scaffold" do
        expect(ExerciseSection::Pattern.normalize_scaffold([ 42, { "a" => 1 }, [ "B:" ], "A:" ]))
          .to eq([ "A:" ])
      end

      it "drops a scaffold made entirely of non-strings" do
        expect(ExerciseSection::Pattern.normalize_scaffold([ 42, true ])).to eq([])
      end

      it "caps the number of labels" do
        expect(ExerciseSection::Pattern.normalize_scaffold((1..10).map { |i| "L#{i}:" }).size)
          .to eq(ExerciseSection::MAX_SCAFFOLD_LABELS)
      end

      it "truncates a label the model let run long" do
        long = ExerciseSection::Pattern.normalize_scaffold([ "x" * 300 ]).first
        expect(long.length).to eq(ExerciseSection::MAX_SCAFFOLD_LABEL_LENGTH)
      end
    end

    describe ".scaffold_template" do
      it "lays out the day's labels with room to write under each" do
        data = { "answer_scaffold" => [ "First:", "Second:" ] }
        expect(ExerciseSection::Pattern.scaffold_template(data)).to eq("First:\n\n\nSecond:\n")
      end

      it "is nil for an unscaffolded kind" do
        expect(ExerciseSection::CodeReview.scaffold_template({ "question" => "q" })).to be_nil
      end
    end

    describe ".substantive_answer" do
      let(:data) { { "answer_scaffold" => [ "Which option, and why:", "Tradeoffs you considered:" ] } }

      it "returns the whole stripped answer for an unscaffolded kind" do
        expect(ExerciseSection::CodeReview.substantive_answer("  the N+1 is in the loop  ", nil))
          .to eq("the N+1 is in the loop")
      end

      it "removes untouched labels so only what the user typed is measured" do
        filled = "Which option, and why:\nOption B\n\nTradeoffs you considered:\nSlower writes\n"
        expect(ExerciseSection::Architecture.substantive_answer(filled, data)).to eq("Option B\n\nSlower writes")
      end

      it "is empty for a pristine scaffold" do
        template = ExerciseSection::Architecture.scaffold_template(data)
        expect(ExerciseSection::Architecture.substantive_answer(template, data)).to eq("")
      end

      it "strips this problem's labels, not the kind's defaults" do
        today    = { "answer_scaffold" => [ "Which cache, and why:", "How you'd invalidate it:" ] }
        pristine = ExerciseSection::Architecture.scaffold_template(today)

        expect(ExerciseSection::Architecture.substantive_answer(pristine, today)).to eq("")
        expect(ExerciseSection::Architecture.substantive_answer(pristine, nil)).to eq(pristine.strip)
      end

      it "keeps everything when the user deleted the scaffold and free-typed" do
        expect(ExerciseSection::Pattern.substantive_answer("I would use a registry object", nil))
          .to eq("I would use a registry object")
      end

      it "keeps a label the user edited, and indentation the user added, by matching whole lines" do
        expect(ExerciseSection::Architecture.substantive_answer("Which option, and why: B\n  indented", data))
          .to eq("Which option, and why: B\n  indented")
      end

      it "ignores surrounding whitespace when matching a label" do
        expect(ExerciseSection::Architecture.substantive_answer("   Which option, and why:   \nB", data)).to eq("B")
      end

      it "treats nil as empty" do
        expect(ExerciseSection::Pattern.substantive_answer(nil, nil)).to eq("")
      end
    end

    describe "labels in what the AI reads" do
      guided_debugging = FakeService::Debugging::GUIDED.merge("support_mode" => "guided")
      [
        [ ExerciseSection::Pattern, {}, "" ],
        [ ExerciseSection::Architecture, {}, "" ],
        [ ExerciseSection::PlanReview, {}, "" ],
        [ ExerciseSection::Debugging, guided_debugging, "Stage 1: " ]
      ].each do |kind, data, stage_prefix|
        context "for #{kind.key}#{' (Guided)' if data.key?('support_mode')}" do
          let(:labels) { kind.scaffold_labels(data) }

          it "keeps the stored text, labels included" do
            written = "#{labels.first}\nMy own words\n#{labels.second}"

            expect(labels).to be_present
            expect(kind.answer_for(written, data)).to eq("#{stage_prefix}#{written}")
            expect(kind.answer_in_words(written, data)).to eq("#{stage_prefix}#{written}")
          end

          it "counts an answer of labels alone as blank" do
            untouched = kind.scaffold_template(data)

            expect(kind.answered?(untouched, data)).to be(false)
            expect(kind.answer_for(untouched, data)).to be_nil
            expect(kind.substantive_answer(untouched, data)).to eq("")
          end
        end
      end
    end
  end

  describe ".layout" do
    it "places each kind in exactly one slot for the default pair, so no kind counts twice in a denominator" do
      expect(described_class.layout(daily: DailyKinds::DEFAULT).values.flatten).to match_array(described_class.offered)
    end
  end

  describe ".resolved_keys" do
    it "never presents more sections than a day holds, even when the provider returns every shape" do
      every_shape = described_class.keys.index_with { {} }

      expect(described_class.resolved_keys(every_shape, daily: DailyKinds::DEFAULT).size).to be <= described_class::MAX_SECTIONS
    end
  end

  describe ".daily_sections_share?" do
    let(:problem_set) { { "code_review" => { "concept" => "n_plus_one" }, "design_comparison" => { "concept" => "n_plus_one" } } }

    it "holds when every daily section carries the concept" do
      expect(described_class.daily_sections_share?(problem_set, "n_plus_one", daily: DailyKinds::DEFAULT)).to be(true)
    end

    it "never holds for an empty pair, which has no section to carry it" do
      expect(described_class.daily_sections_share?(problem_set, "n_plus_one", daily: [])).to be(false)
    end
  end

  describe "MAX_SECTIONS" do
    it "is four, one fewer than the slots, so every day leaves at least one slot empty" do
      expect(described_class::MAX_SECTIONS).to eq(4)
      expect(described_class.layout(daily: DailyKinds::DEFAULT).size).to eq(described_class::MAX_SECTIONS + 1)
    end
  end

  describe ".default_daily?" do
    it "holds for code_review and design_comparison only" do
      expect(described_class.all.select(&:default_daily?)).to eq([ ExerciseSection::CodeReview, ExerciseSection::DesignComparison ])
    end
  end

  describe ".layout" do
    def layout(*keys) = described_class.layout(daily: keys.map { |key| described_class.find(key) })

    it "gives each default daily kind its own slot ahead of pattern, third and fourth" do
      expect(described_class.layout(daily: DailyKinds::DEFAULT)).to eq(
        code_review: [ ExerciseSection::CodeReview ], design_comparison: [ ExerciseSection::DesignComparison ],
        pattern: [ ExerciseSection::Pattern ], third: described_class.thirds, fourth: described_class.fourths
      )
    end

    it "puts the daily kinds first in stored order and a swapped-out default kind after the rotating slots" do
      expect(layout("architecture", "code_review")).to eq(
        architecture: [ ExerciseSection::Architecture ], code_review: [ ExerciseSection::CodeReview ],
        pattern: [ ExerciseSection::Pattern ],
        third: [ ExerciseSection::SecurityReview, ExerciseSection::Challenge, ExerciseSection::ParsonsProblem, ExerciseSection::SystemDesign ],
        fourth: described_class.fourths, design_comparison: [ ExerciseSection::DesignComparison ]
      )
    end

    it "drops a slot the daily kinds empty" do
      expect(layout("pattern", "design_comparison").keys).to eq(%i[pattern design_comparison third fourth code_review])
    end

    it "keeps the other fourths rotating while a fourth kind is daily" do
      expect(layout("code_review", "plan_review"))
        .to include(fourth: [ ExerciseSection::AmbiguityHunt, ExerciseSection::PseudocodeToCode, ExerciseSection::Debugging ])
      expect(layout("code_review", "plan_review").keys).to eq(%i[code_review plan_review pattern third fourth design_comparison])
    end

    it "places each kind in exactly one slot for every pair" do
      described_class.offered.combination(2).each do |pair|
        kinds = described_class.layout(daily: pair).values.flatten
        expect(kinds).to eq(kinds.uniq)
        expect(kinds).to match_array(described_class.offered)
      end
    end
  end

  describe ".resolved_keys" do
    it "caps FakeService's every-kind set at MAX_SECTIONS, keeping both fixed kinds and then slot order" do
      expect(described_class.resolved_keys(FakeService::EXERCISE_PROBLEM_SET, daily: DailyKinds::DEFAULT))
        .to eq(%w[code_review design_comparison pattern architecture])
    end

    it "keeps both fixed kinds first when it has to cut" do
      every_shape = described_class.keys.index_with { {} }

      expect(described_class.resolved_keys(every_shape, daily: DailyKinds::DEFAULT).first(2)).to eq(DailyKinds::DEFAULT.map(&:key))
    end

    it "skips a key whose value is not a section" do
      set = { "code_review" => { "q" => "?" }, "pattern" => "a bare string", "architecture" => nil,
              "challenge" => { "q" => "?" }, "plan_review" => [ "not a hash" ], "ambiguity_hunt" => { "q" => "?" } }

      expect(described_class.resolved_keys(set, daily: DailyKinds::DEFAULT)).to eq(%w[code_review challenge ambiguity_hunt])
    end

    it "keeps the third's precedence over a provider's extra alternates" do
      set = { "code_review" => { "q" => "?" }, "parsons_problem" => { "q" => "?" }, "challenge" => { "q" => "?" },
              "security_review" => { "q" => "?" } }

      expect(described_class.resolved_keys(set, daily: DailyKinds::DEFAULT)).to eq(%w[code_review security_review])
    end

    it "is empty for a set holding no section at all" do
      expect(described_class.resolved_keys({ "code_review" => nil, "bogus" => { "q" => "?" } }, daily: DailyKinds::DEFAULT)).to eq([])
    end

    it "reads a daily third and a rotated third as two sections" do
      set   = { "architecture" => { "q" => "?" }, "code_review" => { "q" => "?" }, "challenge" => { "q" => "?" } }
      daily = [ ExerciseSection::Architecture, ExerciseSection::CodeReview ]

      expect(described_class.resolved_keys(set, daily: daily)).to eq(%w[architecture code_review challenge])
      expect(described_class.resolved_keys(set, daily: DailyKinds::DEFAULT)).to eq(%w[code_review architecture])
    end

    it "reads a daily fourth and a rotated fourth as two sections" do
      set   = { "code_review" => { "q" => "?" }, "plan_review" => { "q" => "?" }, "ambiguity_hunt" => { "q" => "?" } }
      daily = [ ExerciseSection::CodeReview, ExerciseSection::PlanReview ]

      expect(described_class.resolved_keys(set, daily: daily)).to eq(%w[code_review plan_review ambiguity_hunt])
    end
  end

  describe ".all_answer_key_fields" do
    it "is the union of every kind's answer key" do
      expect(described_class.all_answer_key_fields).to match_array(%w[answer_key planted_ambiguities])
      expect([ ExerciseSection::Challenge, ExerciseSection::Architecture, ExerciseSection::ParsonsProblem ]
        .map(&:answer_key_fields)).to all(eq([]))
    end

    it "never lets the judge rewrite a key: no kind's prose fields include one of its key fields" do
      described_class.all.each do |kind|
        expect(kind.prose_fields & kind.answer_key_fields).to be_empty, kind.key
      end
    end

    it "lists answer_key for every kind that plants one, so the two can't disagree" do
      expect(described_class.all.select(&:planted_key?).map(&:answer_key_fields)).to all(include(PlantedKey::FIELD))
    end
  end

  describe ".without_answer_keys" do
    it "drops every kind's answer-key fields and leaves the rest of each section and any non-section value alone" do
      problem_set = {
        "ambiguity_hunt"     => { "request" => "Build a leaderboard", "planted_ambiguities" => [ "ties" ] },
        "design_comparison"  => { "question" => "Which?", "answer_key" => { "better" => "a" } },
        "code_review"        => { "question" => "Find the bug" },
        "notes"              => "not a section"
      }

      expect(described_class.without_answer_keys(problem_set)).to eq(
        "ambiguity_hunt"    => { "request" => "Build a leaderboard" },
        "design_comparison" => { "question" => "Which?" },
        "code_review"       => { "question" => "Find the bug" },
        "notes"             => "not a section"
      )
      expect(problem_set["ambiguity_hunt"]).to have_key("planted_ambiguities")
    end
  end

  describe ".section_without_answer_keys" do
    it "drops every kind's answer-key fields from one section and leaves the section itself alone" do
      section = { "question" => "Which?", "answer_key" => { "better" => "a" }, "planted_ambiguities" => [ "ties" ] }

      expect(described_class.section_without_answer_keys(section)).to eq("question" => "Which?")
      expect(section).to have_key("answer_key")
    end
  end

  describe ".narrow_vocabulary" do
    it "returns the vocabulary unchanged for every kind but design_comparison and system_design, at any rung or none" do
      vocabulary = %w[n_plus_one memoization]

      (described_class.all - [ ExerciseSection::DesignComparison, ExerciseSection::SystemDesign ]).each do |kind|
        expect(kind.narrow_vocabulary(vocabulary)).to equal(vocabulary)
        KindDifficulty::LEVELS.each { |rung| expect(kind.narrow_vocabulary(vocabulary, rung: rung)).to equal(vocabulary) }
      end
    end
  end

  describe ".shown_lines" do
    it "is for the kinds' own boundary checks, not a question the registry answers" do
      expect(described_class.private_methods).to include(:shown_lines)
      expect(ExerciseSection::CodeReview.respond_to?(:shown_lines)).to be(false)
    end
  end

  describe ".usable_text?" do
    it "accepts only a string with something besides whitespace, for the kinds' own boundary checks" do
      expect(described_class.private_methods).to include(:usable_text?)
      expect(ExerciseSection::CodeReview.respond_to?(:usable_text?)).to be(false)
      expect([ "x", nil, "  \n ", 42 ].map { |value| described_class.send(:usable_text?, value) }).to eq([ true, false, false, false ])
    end
  end

  describe ".reject_unusable!" do
    it "leaves a section of a kind with nothing to refuse untouched" do
      section = { "question" => "" }

      (described_class.all - [ ExerciseSection::AmbiguityHunt, ExerciseSection::PseudocodeToCode, ExerciseSection::CodeReview,
                               ExerciseSection::SecurityReview, ExerciseSection::DesignComparison, ExerciseSection::SystemDesign,
                               ExerciseSection::Debugging, ExerciseSection::ParsonsProblem ]).each do |kind|
        expect { kind.reject_unusable!(section) }.not_to change { section }
      end
    end
  end

  describe ".judge_hidden_fields" do
    it "hides nothing for every kind but code_review, which hides every file field and shows its files numbered instead" do
      expect((described_class.all - [ ExerciseSection::CodeReview ]).map(&:judge_hidden_fields)).to all(eq([]))
      expect(ExerciseSection::CodeReview.judge_hidden_fields)
        .to match_array(%w[path code changed changed_lines].flat_map { |part| (1..3).map { |number| "file_#{number}_#{part}" } })
    end
  end

  describe ".judge_attachment" do
    it "is absent for every kind but code_review, and for a single-file code review" do
      section = { "snippet" => "x = 1" }

      expect(described_class.all.map { |kind| kind.judge_attachment(section) }).to all(be_nil)
    end
  end

  describe ".judge_guidance" do
    it "asks for a design solve, an implementation trace or an options check only on the relevant kinds" do
      solved = [ ExerciseSection::DesignComparison, ExerciseSection::SystemDesign ]
      own_line = [ ExerciseSection::Challenge, ExerciseSection::Architecture ]
      expect((described_class.all - solved - own_line).map(&:judge_guidance)).to all(be_nil)
      expect(ExerciseSection::Architecture.judge_guidance).to eq(ExerciseSection::Architecture::OPTIONS_JUDGE_LINE)
      expect(solved.map(&:judge_guidance)).to all(include("Solve it before judging"))
      expect(ExerciseSection::Challenge.judge_guidance).to include("Trace a possible implementation")
    end
  end

  describe ".reference_opens_before_answer?" do
    it "is false only for design_comparison, system_design and debugging, whose reference would give the reason, the design or the cause away" do
      expect(described_class.all.reject { |kind| kind.reference_opens_before_answer?({}) })
        .to eq([ ExerciseSection::DesignComparison, ExerciseSection::SystemDesign, ExerciseSection::Debugging ])
    end
  end

  describe ".judge_solve_options" do
    it "is absent for every kind but design_comparison" do
      expect((described_class.all - [ ExerciseSection::DesignComparison ]).map(&:judge_solve_options)).to all(be_nil)
    end
  end

  describe ".schema_fragment" do
    RUBY_LABEL = "Ruby/Rails".freeze
    JS_LABEL   = "JavaScript/React".freeze

    def parse(kind, label: RUBY_LABEL)
      JSON.parse("{#{kind.schema_fragment(label: label)}}").fetch(kind.key)
    end

    # Asserted over .all so a new kind inherits these invariants without anyone remembering.
    shared_examples "a section kind's schema fragment" do |kind|
      it "is keyed by the kind's own key and parses as JSON" do
        expect(JSON.parse("{#{kind.schema_fragment(label: RUBY_LABEL)}}").keys).to eq([ kind.key ])
      end

      it "defines a concept and a scenario" do
        expect(parse(kind)).to include("concept", "scenario")
      end

      it "asks for a teaching_note exactly when the judge may rewrite one" do
        expect(parse(kind).key?("teaching_note")).to eq(kind.prose_fields.include?("teaching_note"))
      end

      it "names only the language it was given, never a hardcoded one" do
        expect(parse(kind, label: JS_LABEL).to_s).not_to include(RUBY_LABEL)
        expect(parse(kind, label: RUBY_LABEL).to_s).not_to include(JS_LABEL)
      end

      it "asks for a diagram only when the kind is diagrammable" do
        expect(parse(kind).key?("diagram")).to eq(kind.diagrammable?)
      end

      it "asks for an answer_scaffold only when the kind is scaffolded" do
        expect(parse(kind).key?("answer_scaffold")).to eq(kind.scaffolded?)
      end

      it "asks for no glossary array, a field no page renders" do
        expect(parse(kind)).not_to have_key("glossary")
      end
    end

    ExerciseSection.offered.each do |kind|
      context kind.key do
        it_behaves_like "a section kind's schema fragment", kind
      end
    end

    it "raises rather than silently omitting a section for a kind that defines none" do
      undefined_kind = Class.new(ExerciseSection)
      expect { undefined_kind.schema_fragment(label: RUBY_LABEL) }
        .to raise_error(NotImplementedError, /schema_fragment/)
    end

    describe ExerciseSection::CodeReview do
      it "defers the snippet's language description to the guidance instruction" do
        expect(parse(described_class)["snippet"]).to eq("string — ~10-15 lines, matching the code_review snippet instruction above")
        expect(parse(described_class, label: JS_LABEL)["snippet"]).to eq("string — ~10-15 lines, matching the code_review snippet instruction above")
      end
    end

    describe ExerciseSection::Pattern do
      it "demands a self-contained question that references no snippet" do
        expect(parse(described_class)["question"]).to include("fully self-contained")
      end

      it "asks for no reference block" do
        expect(parse(described_class).keys).to contain_exactly(
          "title", "why", "question", "scenario", "teaching_note", "concept", "answer_scaffold", "diagram"
        )
      end
    end

    describe ExerciseSection::Challenge do
      it "asks for starter code" do
        expect(parse(described_class)).to have_key("starter_code")
      end
    end

    describe ExerciseSection::Architecture do
      it "asks for options and a tradeoffs-plural reference" do
        fragment = parse(described_class)
        expect(fragment).to have_key("options")
        expect(fragment["reference"]).to have_key("tradeoffs")
      end

      it "caps the scenario at 2-3 sentences and 2-3 constraints, with no team size" do
        scenario = parse(described_class)["scenario"]
        expect(scenario).to include("2-3 sentences", "2-3 concrete constraints")
        expect(scenario).not_to include("team size")
      end

      it "caps the question at one sentence" do
        expect(parse(described_class)["question"]).to include("ONE sentence")
      end

      it "asks for a Mermaid diagram inside the reference, where this kind's one diagram lives" do
        expect(parse(described_class)["reference"]["diagram"]).to match(/mermaid/i)
      end

      it "asks for no starter code" do
        expect(parse(described_class)).not_to have_key("starter_code")
      end
    end

    describe ExerciseSection::SecurityReview do
      it "asks for a vulnerable snippet and a mitigation question" do
        fragment = parse(described_class)
        expect(fragment["snippet"]).to include("exploitable vulnerability")
        expect(fragment["question"].downcase).to include("mitigate")
      end

      it "labels both the snippet and the reference's code example" do
        fragment = parse(described_class, label: JS_LABEL)
        expect(fragment["snippet"]).to include("#{JS_LABEL} code")
        expect(fragment["reference"]["code_example"]).to include("#{JS_LABEL} code")
      end

      it "shapes its reference like a normal concept reference, not architecture's" do
        expect(parse(described_class)["reference"].keys)
          .to contain_exactly("tagline", "explanation", "code_example", "senior_lens")
      end
    end

    describe ExerciseSection::ParsonsProblem do
      it "asks for blocks in the correct final order" do
        expect(parse(described_class)["blocks"].join(" ")).to match(/IN THE CORRECT FINAL ORDER/)
      end
    end

    describe ExerciseSection::PlanReview do
      it "asks for a plan excerpt carrying planted flaws" do
        expect(parse(described_class)["plan_excerpt"]).to include("planted flaws")
      end
    end

    describe ExerciseSection::AmbiguityHunt do
      it "asks for a vague request and exactly PLANTED_COUNT planted ambiguities" do
        fragment = parse(described_class)
        expect(fragment["request"]).to include("vague feature request")
        expect(fragment["planted_ambiguities"].join(" "))
          .to include("exactly #{ExerciseSection::AmbiguityHunt::PLANTED_COUNT} total")
      end
    end
  end

  describe ".generation_guidance" do
    RAILS_VOCAB = ConceptVocabulary::RAILS_CONCEPTS.freeze

    def guidance(kind, vocabulary:, label: "Ruby/Rails", mode: nil, artifact: nil, test_framework: nil, source: nil)
      kind.generation_guidance(vocabulary: vocabulary, label: label, mode: mode,
                                artifact: artifact, test_framework: test_framework, source: source)
    end

    it "is accepted by every kind with the full context the assembler passes" do
      ExerciseSection.offered.each do |kind|
        expect { guidance(kind, vocabulary: RAILS_VOCAB, mode: :application_code,
                                 artifact: "a Rails migration", test_framework: "an RSpec-style",
                                 source: RealSource::APPLICATION_CODE.first) }
          .not_to raise_error, "#{kind} rejected the assembler's context"
      end
    end

    describe ExerciseSection::CodeReview do
      it "names its own vocabulary and no other kind's" do
        text = guidance(described_class, vocabulary: RAILS_VOCAB)
        expect(text).to include("Choose the code_review concept from this vocabulary")
        expect(text).to include("n_plus_one")
        expect(text).not_to include("pattern concept")
      end

      # Production subtracts data-modeling concepts for these modes; without that, `unsafe_migration` collides below.
      let(:non_schema_vocabulary) { RAILS_VOCAB - ConceptVocabulary::DATA_MODELING_CONCEPTS }

      it "asks for application code by default" do
        text = guidance(described_class, vocabulary: non_schema_vocabulary, mode: :application_code)
        expect(text).to include("realistic Ruby/Rails code")
        expect(text).not_to include("test file")
        expect(text).not_to include("migration")
      end

      it "asks for a test file on a test-file day" do
        text = guidance(described_class, vocabulary: non_schema_vocabulary, mode: :test_file,
                                          test_framework: "an RSpec-style")
        expect(text).to include("an RSpec-style Ruby/Rails test file")
        expect(text).not_to include("migration")
      end

      it "is handed exactly the vocabulary ingest resolves for these modes" do
        %i[application_code test_file].each do |mode|
          expect(ConceptVocabulary.selectable_for_section("code_review", "ruby_rails", mode: mode))
            .to eq(non_schema_vocabulary)
        end
      end

      it "asks for the language's schema artifact on a schema-review day" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::DATA_MODELING_CONCEPTS,
                                          label: "Ruby/Rails", mode: :schema_review,
                                          artifact: "a Rails migration")
        expect(text).to include("a Rails migration, ~10-15 lines, containing one planted data-modeling flaw")
        expect(text).to include("missing_index")
        expect(text).not_to include("n_plus_one")
      end
    end

    describe ExerciseSection::Pattern do
      it "names its own vocabulary and no other kind's" do
        text = guidance(described_class, vocabulary: RAILS_VOCAB)
        expect(text).to include("Choose the pattern concept from this vocabulary")
        expect(text).to include("n_plus_one")
        expect(text).not_to include("code_review concept")
      end
    end

    it "has no kind stating another kind's vocabulary" do
      ExerciseSection.offered.each do |kind|
        next if [ ExerciseSection::CodeReview, ExerciseSection::Pattern ].include?(kind)

        text = guidance(kind, vocabulary: ConceptVocabulary.for_section(kind.key, "ruby_rails"))
        expect(text).not_to include("code_review and pattern concepts"), "#{kind.key} still speaks for code_review"
        expect(text).not_to include("each section's concept"), "#{kind.key} still speaks for every section"
      end
    end

    describe ExerciseSection::Architecture do
      it "names the architecture vocabulary for its own section" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::ARCHITECTURE_CONCEPTS)
        expect(text).to include("SEPARATE vocabulary", "service_boundaries")
      end

      it "demands a short scenario and drops the old team-size/budget/timeline list" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::ARCHITECTURE_CONCEPTS)
        expect(text).to include("~50 words maximum")
        expect(text).to include("Do NOT stack scale figures")
      end

      it "says the diagram shows the structure under decision, not how to decide" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::ARCHITECTURE_CONCEPTS)
        expect(text).to include("not a flowchart of how to decide")
      end
    end

    describe ExerciseSection::SecurityReview do
      it "frames the section adversarially and restricts the vocabulary to security concepts" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::RAILS_SECURITY_CONCEPTS)
        expect(text).to include("SECURITY REVIEW", "exploitable vulnerability")
        expect(text).to include("these are the ONLY concepts security_review may use")
        expect(text).to include("mass_assignment_protection")
        expect(text).not_to include("memoization")
      end

      it "names the day's language for the snippet's realism bar" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::JS_SECURITY_CONCEPTS, label: "JavaScript/React")
        expect(text).to include("realistic JavaScript/React code")
      end

      it "says nothing about code_review and pattern's vocabulary" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::RAILS_SECURITY_CONCEPTS)
        expect(text).not_to include("Choose the code_review and pattern concepts")
        expect(text).not_to include("Choose each section's concept")
      end
    end

    describe ExerciseSection::ParsonsProblem do
      it "asks for 5-8 correct-order blocks that are never bare tokens" do
        text = guidance(described_class, vocabulary: RAILS_VOCAB)
        expect(text).to include("5 to 8 short code blocks IN THE CORRECT FINAL ORDER")
        expect(text).to include("never a single token")
      end

      it "names its own vocabulary and no other kind's" do
        text = guidance(described_class, vocabulary: RAILS_VOCAB)
        expect(text).to include("Choose the parsons_problem concept from this vocabulary")
        expect(text).to include("n_plus_one")
      end
    end

    describe ExerciseSection::Challenge do
      it "asks starter_code to scaffold without giving the answer" do
        text = guidance(described_class, vocabulary: RAILS_VOCAB)
        expect(text).to include("without giving away the answer")
      end

      it "names its own vocabulary and no other kind's" do
        text = guidance(described_class, vocabulary: RAILS_VOCAB)
        expect(text).to include("Choose the challenge concept from this vocabulary")
        expect(text).to include("n_plus_one")
      end
    end

    describe ExerciseSection::PlanReview do
      it "asks for 2-3 planted flaws spanning levels, never three of a kind" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::PLAN_REVIEW_CONCEPTS)
        expect(text).to include("2-3 planted flaws that span levels")
        expect(text).to include("never three of the same category")
      end

      it "restricts the concept to the plan_review vocabulary" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::PLAN_REVIEW_CONCEPTS)
        expect(text).to include("scope_creep")
        expect(text).not_to include("memoization")
      end
    end

    describe ExerciseSection::AmbiguityHunt do
      it "asks for exactly PLANTED_COUNT planted ambiguities" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::AMBIGUITY_HUNT_CONCEPTS)
        expect(text).to include("EXACTLY #{ExerciseSection::AmbiguityHunt::PLANTED_COUNT} deliberately planted ambiguities")
      end

      it "forbids leaking the planted list into any field the engineer reads" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::AMBIGUITY_HUNT_CONCEPTS)
        expect(text).to include("HIDDEN test data")
        expect(text).to include('Never restate, hint at, or echo any of it inside "request", "question", or "teaching_note"')
      end

      it "restricts the concept to the ambiguity_hunt vocabulary" do
        text = guidance(described_class, vocabulary: ConceptVocabulary::AMBIGUITY_HUNT_CONCEPTS)
        expect(text).to include("undefined_scope_boundary")
        expect(text).not_to include("memoization")
      end
    end
  end

  describe ".review_context" do
    it "is required of every kind" do
      expect { ExerciseSection.review_context(section: {}, answer: nil, rating: nil) }
        .to raise_error(NotImplementedError, /must implement/)
    end
  end

  describe ".judge_task" do
    it "is required of every kind" do
      expect { ExerciseSection.judge_task }.to raise_error(NotImplementedError, /must state its task/)
    end
  end

  describe ".answer_lines" do
    it "marks an absent answer and rating rather than rendering blanks" do
      expect(ExerciseSection.answer_lines(nil, nil))
        .to eq("Their answer: (skipped)\nTheir self-rating: (none given)")
    end
  end

  describe "grading note per kind" do
    it "answers for every registered kind, so no caller has to branch on section" do
      ExerciseSection.all.each do |kind|
        note = kind.grading_note(section: {}, answer: nil)
        expect(note).to be_a(String), "#{kind}.grading_note did not return a String"
      end
    end

    it "grounds parsons in the verified mismatch count rather than the raw answer" do
      note = ExerciseSection::ParsonsProblem.grading_note(
        section: { "blocks" => %w[a b c d e] }, answer: "order:0,2,1,3,4"
      )

      expect(note).to match(/2 block\(s\) out of place/)
      expect(note).to include("Correct blocks, in order:")
    end

    it "does not report a parsons answer padded with extra ids as an exact match, a count the model may not re-judge" do
      note = ExerciseSection::ParsonsProblem.grading_note(
        section: { "blocks" => %w[a b c d e] }, answer: "order:0,1,2,3,4,999"
      )

      expect(note).to match(/5 block\(s\) out of place/)
      expect(note).not_to include("exact match")
    end
  end

  describe "walkthrough note per kind" do
    let(:two_files) do
      { "blocks" => %w[a b], "file_1_path" => "app/models/order.rb", "file_1_code" => "a = 1", "file_1_changed_lines" => [ 1 ],
        "file_2_path" => "app/models/item.rb", "file_2_code" => "b = 2", "file_2_changed_lines" => [] }
    end

    it "is empty for every kind but parsons, so shared code needs no branch" do
      (ExerciseSection.all - [ ExerciseSection::ParsonsProblem ]).each do |kind|
        expect(kind.walkthrough_note(section: two_files)).to eq(""), kind.key
      end
    end

    it "gives parsons the correct order and nothing about a score" do
      note = ExerciseSection::ParsonsProblem.walkthrough_note(section: { "blocks" => %w[a b c] })

      expect(note).to include("Correct blocks, in order: 1. a / 2. b / 3. c")
      expect(note).not_to match(/rating|out of place|misplaced|verified|scored/i)
    end

    it "says the exercise data is unavailable for a parsons section with no blocks" do
      note = ExerciseSection::ParsonsProblem.walkthrough_note(section: {})

      expect(note).to include("unavailable")
      expect(note).not_to include("Correct blocks")
    end

    it "never counts a parsons section with no blocks as answered, whatever order is stored" do
      expect(ExerciseSection::ParsonsProblem.answered?("order:1,0", {})).to be(false)
    end
  end

  describe "review context per kind" do
    it "is implemented by every offered kind" do
      ExerciseSection.offered.each do |kind|
        expect { kind.review_context(section: {}, answer: "a", rating: "right_level") }
          .not_to raise_error, "#{kind} does not implement .review_context"
      end
    end

    it "gives parsons no answer line, since the ordering is scored in Ruby rather than read" do
      context = ExerciseSection::ParsonsProblem.review_context(
        section: { "title" => "Restock", "question" => "Order these" },
        answer: "order:2,1", rating: "right_level"
      )

      expect(context).to include("Restock", "Order these", "right_level")
      expect(context).not_to include("Their answer:")
    end

    it "carries the challenge's scenario and starter code, which the answer is written against" do
      context = ExerciseSection::Challenge.review_context(
        section: { "question" => "Implement restock", "scenario" => "inventory restocking service",
                   "starter_code" => "def restock(item)\nend" },
        answer: "def restock(item); item.save; end", rating: "right_level"
      )

      expect(context).to include("inventory restocking service", "def restock(item)")
    end

    it "omits the challenge's optional fields rather than rendering them empty" do
      context = ExerciseSection::Challenge.review_context(
        section: { "question" => "Implement restock" }, answer: "a", rating: nil
      )

      expect(context).not_to include("Scenario:", "Starter code")
    end

    it "carries the pattern's scenario, which the page shows beside the question" do
      context = ExerciseSection::Pattern.review_context(
        section: { "title" => "Observer", "question" => "How would you decouple it?",
                   "scenario" => "checkout that charges a card and sends a receipt" },
        answer: "a", rating: nil
      )

      expect(context).to include("Scenario: checkout that charges a card and sends a receipt")
    end

    it "omits the pattern's scenario line when the section carries none" do
      context = ExerciseSection::Pattern.review_context(section: { "title" => "Observer", "question" => "How?" }, answer: "a", rating: nil)

      expect(context).not_to include("Scenario:")
    end

    it "carries the architecture options the grading note asks the reviewer to weigh" do
      context = ExerciseSection::Architecture.review_context(
        section: { "title" => "Queue", "question" => "Which?", "scenario" => "10k jobs/min",
                   "options" => [ "Solid Queue", "Sidekiq" ] },
        answer: "Solid Queue", rating: nil
      )

      expect(context).to include("Solid Queue", "Sidekiq")
    end

    it "omits the architecture option line when the section carries none" do
      context = ExerciseSection::Architecture.review_context(
        section: { "title" => "Queue", "question" => "Which?", "scenario" => "10k jobs/min" },
        answer: "a", rating: nil
      )

      expect(context).not_to include("Options offered:")
    end

    it "carries the ambiguity hunt's hidden answer key, which is what coverage is graded against" do
      context = ExerciseSection::AmbiguityHunt.review_context(
        section: { "title" => "Sharing", "question" => "What's unclear?",
                   "request" => "Let users share things",
                   "planted_ambiguities" => [ "which things", "with whom" ] },
        answer: "who can see it", rating: nil
      )

      expect(context).to include("which things", "with whom")
    end

    it "shows the code under review for code_review" do
      context = ExerciseSection::CodeReview.review_context(
        section: { "question" => "What's wrong?", "snippet" => "User.all.each" },
        answer: "n+1", rating: "too_hard"
      )

      expect(context).to include("What's wrong?", "User.all.each", "n+1", "too_hard")
    end

    it "carries a grounded migration's current schema, labelled as the real table" do
      context = ExerciseSection::CodeReview.review_context(
        section: { "question" => "What's wrong?", "snippet" => "add_index :things, :user_id",
                   "current_schema" => %(create_table "things" do |t|\nend) },
        answer: "a", rating: nil
      )

      expect(context).to include(%(create_table "things" do |t|))
      expect(context).to include("the real table(s) as they stand today")
    end

    it "is unchanged for code_review when the section carries no current schema" do
      context = ExerciseSection::CodeReview.review_context(
        section: { "question" => "What's wrong?", "snippet" => "User.all.each" },
        answer: "n+1", rating: "too_hard"
      )

      expect(context).to eq(<<~CONTEXT.chomp)
        Code Review question: What's wrong?
        Code snippet: User.all.each
        #{ExerciseSection.answer_lines("n+1", "too_hard")}
      CONTEXT
    end
  end

  describe ".pickable" do
    it "is every offered kind, in registry order, for the default pair" do
      expect(described_class.pickable(daily: DailyKinds::DEFAULT)).to eq(described_class.offered)
    end

    it "keeps the other fourths while a fourth is daily" do
      daily = [ ExerciseSection::CodeReview, ExerciseSection::PlanReview ]

      expect(described_class.pickable(daily: daily)).to eq(described_class.offered)
    end
  end

  describe ".rotatable" do
    it "includes singleton and grouped optional kinds" do
      expect(described_class.rotatable(daily: DailyKinds::DEFAULT)).to match_array([ ExerciseSection::Pattern ] + described_class.thirds + described_class.fourths)
    end

    it "leaves out only the daily kinds, so the other fourths rotate beside a daily fourth" do
      expect(described_class.rotatable(daily: [ ExerciseSection::Challenge, ExerciseSection::PlanReview ]))
        .to match_array([ ExerciseSection::CodeReview, ExerciseSection::DesignComparison, ExerciseSection::Pattern,
                          ExerciseSection::Architecture, ExerciseSection::SecurityReview, ExerciseSection::ParsonsProblem,
                          ExerciseSection::AmbiguityHunt, ExerciseSection::PseudocodeToCode, ExerciseSection::SystemDesign,
                          ExerciseSection::Debugging ])
    end

    it "omits the regular pair" do
      expect(described_class.rotatable(daily: DailyKinds::DEFAULT))
        .not_to include(ExerciseSection::CodeReview, ExerciseSection::DesignComparison)
    end
  end
end

RSpec.describe ExerciseSection, "judge facets" do
  it "gives every kind a task and prose fields drawn from its own schema" do
    ExerciseSection.offered.each do |kind|
      expect(kind.judge_task).to be_a(String).and(satisfy { |s| s.length > 20 })
      expect(kind.prose_fields).to include("question")
      expect(kind.prose_fields).not_to include("concept", "snippet", "starter_code", "blocks", "plan_excerpt", "planted_ambiguities", "problem_statement", "answer_scaffold", "diagram", "options",
                                               "piece_a", "piece_b", "answer_key")
    end
  end

  it "marks the discovery kinds" do
    expect(ExerciseSection.all.select(&:discovery?).map(&:key))
      .to match_array(%w[code_review design_comparison security_review plan_review parsons_problem])
  end

  it "gives a type control to exactly the kinds with standing types" do
    expect(ExerciseSection.all.select(&:type_control?)).to eq(ExerciseSection.all.select { |kind| kind.standing_variants.any? })
    expect(ExerciseSection.all.select(&:type_control?))
      .to eq([ ExerciseSection::CodeReview, ExerciseSection::Pattern, ExerciseSection::Architecture, ExerciseSection::SystemDesign, ExerciseSection::Debugging ])
  end
end

RSpec.describe ExerciseSection, ".answered?" do
  let(:plan_review) { ExerciseSection.find("plan_review") }
  let(:labels) { plan_review.default_scaffold }

  it "is false for a blank answer" do
    expect(ExerciseSection::CodeReview.answered?("  ")).to be(false)
    expect(ExerciseSection::CodeReview.answered?(nil)).to be(false)
  end

  it "is false for a scaffold with only its template labels" do
    expect(plan_review.answered?(plan_review.scaffold_template)).to be(false)
  end

  it "counts a short answer, which answer_for returns as written" do
    expect(ExerciseSection::CodeReview.answered?("  N+1?\n")).to be(true)
    expect(ExerciseSection::CodeReview.answer_for("  N+1?\n")).to eq("  N+1?\n")
  end

  it "counts a short answer typed under the scaffold labels" do
    typed = "#{labels.first}\nN+1?\n\n#{labels.last}"

    expect(plan_review.answered?(typed)).to be(true)
    expect(plan_review.answer_for(typed)).to eq(typed)
  end
end
