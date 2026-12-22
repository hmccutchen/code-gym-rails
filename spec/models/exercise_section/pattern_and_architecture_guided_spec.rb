require "rails_helper"

RSpec.describe "Guided steps on Pattern and Architecture" do
  pattern = ExerciseSection::Pattern
  architecture = ExerciseSection::Architecture

  def ingest(kind, section, mode:)
    ProblemSetIngest.call({ kind.key => section.deep_dup }, language: "ruby_rails", expected_keys: [ kind.key ],
      daily: DailyKinds::DEFAULT, pitched_at: { kind.key => "junior" }, support_modes: ({ kind.key => mode } if mode).to_h)
  end

  def delivered(kind, section, mode:) = ingest(kind, section, mode: mode).problem_set.fetch(kind.key)

  def refusal(kind, section, mode:)
    ingest(kind, section, mode: mode)
    nil
  rescue ProviderError::UnusableSectionError => error
    error.code
  end

  def fixtures(kind) = FakeService.const_get(kind.name.demodulize)

  [ pattern, architecture ].each do |kind|
    describe kind.key do
      let(:guided) { fixtures(kind)::GUIDED.deep_dup }
      let(:independent) { fixtures(kind)::INDEPENDENT.deep_dup }
      let(:stored_guided) { delivered(kind, guided, mode: "guided") }
      let(:stored_independent) { delivered(kind, independent, mode: "independent") }

      describe "registration" do
        it "offers its Guided and Independent modes in Add and in Setup" do
          expect(kind.support_variants.map(&:key)).to eq(%W[#{kind.key}_guided #{kind.key}_independent])
          expect(kind.addition_variants).to eq(kind.support_variants)
          expect(kind.standing_variants).to eq(kind.support_variants)
          expect(kind.type_control?).to be(true)
        end

        it "defaults to Guided at junior until the passes in a row, and to Independent at every other rung" do
          passes = ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT

          expect(kind.default_support_mode("junior")).to eq("guided")
          expect(kind.default_support_mode("junior", guided_passes: passes - 1)).to eq("guided")
          expect(kind.default_support_mode("junior", guided_passes: passes)).to eq("independent")
          %w[mid_level senior principal_engineer].each do |rung|
            expect(kind.default_support_mode(rung)).to eq("independent")
          end
        end

        it "declares answer_key only when its steps key a choice, and the list of answer-key fields stays at two entries" do
          expect(kind.answer_key_fields).to eq(kind.guided_steps.choices ? [ "answer_key" ] : [])
          expect(ExerciseSection.all_answer_key_fields.size).to eq(2)
        end
      end

      describe "the boundary" do
        it "stores an Independent section exactly as before, with only the mode stamped" do
          expect(stored_independent.except("support_mode", "pitched_at")).to eq(delivered(kind, independent, mode: nil).except("pitched_at"))
          expect(stored_independent).to include("support_mode" => "independent")
          expect(stored_independent).not_to include("parts", "synthesis", "answer_key")
        end

        it "refuses steps on an Independent section and on a section planned with no mode" do
          expect(refusal(kind, independent.merge(guided.slice("parts", "synthesis")), mode: "independent")).to eq("#{kind.key}.parts_unexpected")
          expect(refusal(kind, independent.merge("synthesis" => "Describe it."), mode: nil)).to eq("#{kind.key}.parts_unexpected")
        end

        it "refuses too few or too many steps on a Guided section" do
          config = kind.guided_steps
          few = Array.new(config.part_count.min - 1) { { "prompt" => "Say how it works." } }
          many = Array.new(config.part_count.max + 1) { { "prompt" => "Say how it works." } }

          [ few, many ].each { |parts| expect(refusal(kind, guided.merge("parts" => parts), mode: "guided")).to eq("#{kind.key}.parts_unusable") }
        end

        it "ends the stored steps with the synthesis as a written step, and stamps Guided" do
          expect(stored_guided["parts"].last).to eq("id" => "synthesis", "prompt" => guided["synthesis"])
          expect(stored_guided).to include("support_mode" => "guided")
          expect(stored_guided).not_to include("synthesis")
        end
      end

      describe "the answer" do
        it "drops the scaffold on a stepped section and keeps it on an Independent one" do
          expect(kind.scaffold_labels(stored_guided)).to eq([])
          expect(kind.scaffold_labels(stored_independent)).to eq(independent["answer_scaffold"])
        end

        it "takes a structured answer, where every step left blank is unanswered" do
          blank = StructuredAnswer.encode({ "synthesis" => " " }, stored_guided)
          given = StructuredAnswer.encode({ "synthesis" => "A job that retries." }, stored_guided)

          expect(DailyResponse.answered?(kind.key, blank, stored_guided)).to be(false)
          expect(DailyResponse.answered?(kind.key, given, stored_guided)).to be(true)
        end
      end

      describe "what reaches a provider before review" do
        it "judges a Guided section on its steps, never showing the key or the mode" do
          prompt = SectionJudgePrompt.generate(kind: kind, section: stored_guided, rung: "junior", locked: false)[:prompt]

          expect(prompt).to include(kind.guided_judge_task, kind.guided_judge_line, guided["parts"].first["prompt"])
          expect(prompt).not_to include("support_mode", "answer_key", *guided["parts"].filter_map { |part| part["why"] })
        end

        it "judges an Independent section with the task and guidance it always had" do
          prompt = SectionJudgePrompt.generate(kind: kind, section: stored_independent, rung: "junior", locked: false)[:prompt]

          expect(prompt).to include(kind.judge_task)
          expect(prompt).not_to include(kind.guided_judge_line)
        end

        it "gives the duck and the explanation the steps, never a key" do
          context = SectionContext.render(stored_guided)

          expect(context).to include(*guided["parts"].map { |part| part["prompt"] }, guided["synthesis"])
          expect(context).not_to include("answer_key", "guided", *guided["parts"].filter_map { |part| part["why"] })
          expect(context).to eq(SectionContext.render(ExerciseSection.section_without_answer_keys(stored_guided)))
        end

        it "asks for steps and no scaffold only in Guided mode" do
          schema = ->(mode) { kind.schema_fragment(label: "x", support_mode: mode) }

          expect(schema.call("guided")).to include('"parts"', '"synthesis"')
          expect(schema.call("guided")).not_to include('"answer_scaffold"')
          expect(schema.call("independent")).to include('"answer_scaffold"')
          expect(schema.call("independent")).not_to include('"parts"', '"synthesis"')
          expect(schema.call("independent")).to eq(schema.call(nil))
          expect(kind.generation_guidance(vocabulary: [ "x" ], label: "x", support_mode: "independent"))
            .to eq(kind.generation_guidance(vocabulary: [ "x" ], label: "x"))
        end
      end

      describe "grading" do
        it "grades a Guided answer step by step and an Independent answer as written" do
          answer = StructuredAnswer.encode({ "synthesis" => "The SYNTHESIS-ANSWER." }, stored_guided)

          expect(kind.review_context(section: stored_guided, answer: answer, rating: "right_level"))
            .to include("Support: Guided", "The SYNTHESIS-ANSWER.", "Their self-rating: right_level")
          expect(kind.review_context(section: stored_independent, answer: "A plain answer.", rating: nil))
            .to eq(kind.review_context(section: independent, answer: "A plain answer.", rating: nil))
          expect(kind.review_context(section: stored_independent, answer: "A plain answer.", rating: nil)).not_to include("Support:")
        end

        it "adds the guided sentence to the grading note only for a Guided section" do
          expect(kind.grading_note(section: stored_guided, answer: "")).to include(kind.guided_grading_sentence)
          expect(kind.grading_note(section: stored_independent, answer: "")).to eq(kind.grading_note(section: independent, answer: ""))
          expect(kind.grading_note(section: stored_independent, answer: "")).not_to include(kind.guided_grading_sentence)
        end
      end

      describe "evidence" do
        it "counts only an Independent section as mastery evidence" do
          expect(kind.mastery_evidence?(stored_guided)).to be(false)
          expect(kind.mastery_evidence?(stored_independent)).to be(true)
        end

        def reviewed(kind, section)
          concept = section["concept"]
          exercise = DailyExercise.new(date: Date.current, language: "ruby_rails", generated_at: Time.current,
            problem_set: { kind.key => section }, section_order: [ kind.key ])
          DailyResponse.new(daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
            answers: { kind.key => "An answer of some length." }, concept_tags: { kind.key => concept },
            section_ratings: { kind.key => "right_level" },
            ai_review: { kind.key => { "rating" => "solid", "correct" => "c", "rubric" => ReviewedSectionResults::RUBRIC_VERSION } })
        end

        it "holds no rung and feeds no level suggestion from a Guided section, as it does from an Independent one" do
          guided_response, independent_response = [ stored_guided, stored_independent ].map { |section| reviewed(kind, section) }
          held = ->(response) { RungLedger.new([ response ]).held(guided["concept"], ConceptBucket.for(kind.key, "ruby_rails")) }

          expect(guided_response.mastery_evidence?(kind.key)).to be(false)
          expect([ held.call(guided_response), held.call(independent_response) ]).to eq([ nil, "junior" ])
          expect(ReviewedSectionResults.for(guided_response, require_rubric: true)).to eq([])
          expect(ReviewedSectionResults.for(independent_response, require_rubric: true).map(&:kind)).to eq([ kind.key ])
        end
      end

      it "renders its Guided generation prompt exactly as recorded" do
        user = User.new(email: "#{kind.key}-guided-snapshot@example.com", skill_level: "junior", focus_areas: [])
        slot = kind == pattern ? { pattern: :pattern, third: nil } : { pattern: nil, third: :architecture }
        text = render_generation_prompt(user, "ruby_rails", fourth: nil, **slot, daily_kinds: DailyKinds::DEFAULT,
          support_modes: { kind.key => "guided" }, only: kind)

        expect_prompt_snapshot("generation_user__#{kind.key}__guided", text)
      end

      it "renders its Guided judge prompt exactly as recorded" do
        Kernel.srand(3)
        expect_prompt_snapshot("judge__#{kind.key}_guided__prompt",
          SectionJudgePrompt.generate(kind: kind, section: stored_guided, rung: "junior", locked: false)[:prompt])
      end
    end
  end

  describe "Pattern's choices" do
    let(:guided) { FakeService::Pattern::GUIDED.deep_dup }
    let(:stored) { delivered(pattern, guided, mode: "guided") }

    it "moves each choice's best option into the answer key and keeps the written step written" do
      steps = ExerciseSection::GuidedSteps.read(stored)

      expect(steps.map(&:choice?)).to eq([ true, true, false, false ])
      expect(steps.first(2).map(&:sample_text)).to eq(guided["parts"].first(2).map { |part| part["best_option"] })
      expect(stored.dig("answer_key", "parts").keys).to eq(%w[part_1 part_2])
    end

    it "counts a different choice as a miss only when it fails the stated problem, never for not being the named pattern" do
      note = pattern.grading_note(section: stored, answer: "")

      expect(note).to include("the sample design's choice, not the only right answer")
      expect(note).not_to include("answer scaffold")
      expect(pattern.miss_reason).to include("Never give 'it isn't the named pattern' as the reason")
    end

    it "asks the steps to leave the one issue for the learner to find, only when the concept calls for one" do
      guidance = pattern.generation_guidance(vocabulary: [ "x" ], label: "x", support_mode: "guided")

      expect(guidance).to include("3-4 steps", "When the concept calls for one findable issue, no step names it or points at it.")
      expect(guidance).not_to include("The section still holds the one findable issue")
    end
  end

  describe "Architecture's written steps" do
    let(:guided) { FakeService::Architecture::GUIDED.deep_dup }
    let(:stored) { delivered(architecture, guided, mode: "guided") }

    it "takes one step per constraint, from the one constraint count the scenario prose reads" do
      expect(architecture.guided_steps.part_count).to eq(architecture::CONSTRAINT_COUNT)

      stub_const("ExerciseSection::Architecture::CONSTRAINT_COUNT", (3..5))
      texts = [ architecture.generation_guidance(vocabulary: [ "x" ], label: "x"), architecture.schema_fragment(label: "x") ]

      expect(texts).to all(include("3-5 concrete constraints"))
      expect(texts.join).not_to include("2-3 concrete constraints", "2-3 constraints")
    end

    it "takes written steps only, refusing a step that offers a choice" do
      choice = { "prompt" => "Pick one.", "best_option" => "A job.", "other_options" => [ "Inline." ], "why" => "Retries." }

      expect(refusal(architecture, guided.merge("parts" => [ guided["parts"].first, choice ]), mode: "guided")).to eq("architecture.parts_unusable")
      expect(ExerciseSection::GuidedSteps.read(stored).map(&:choice?)).to all(be(false))
    end

    it "stores no answer key and keeps its options, so recall stays safe beside it in either mode" do
      independent = delivered(architecture, FakeService::Architecture::INDEPENDENT.deep_dup, mode: "independent")

      expect(stored).not_to include("answer_key")
      expect(stored["options"]).to eq(guided["options"])
      [ stored, independent ].each do |section|
        exercise = DailyExercise.new(language: "ruby_rails", section_order: %w[architecture],
          problem_set: { "architecture" => section.merge("concept" => "build_vs_buy") })
        expect(RecallSafety.safe?(RecallQuestionBank.all.first, exercise)).to be(true), section["support_mode"]
      end
    end

    describe "the reference, held until the learner submits in Guided mode" do
      let(:independent) { delivered(architecture, FakeService::Architecture::INDEPENDENT.deep_dup, mode: "independent") }
      let(:tagline) { guided.dig("reference", "tagline") }

      def judge_prompt(section) = SectionJudgePrompt.generate(kind: ExerciseSection::Architecture, section: section, rung: "junior", locked: false)[:prompt]

      it "keeps a Guided section's reference from the judge, and shows an Independent one's as before" do
        expect(stored["reference"]).to be_present
        expect(judge_prompt(stored)).not_to include(tagline, '"reference"')
        expect(judge_prompt(independent)).to include(independent.dig("reference", "tagline"))
        expect(architecture.judge_visible(independent)).to eq(ExerciseSection.section_without_answer_keys(independent)
          .except(*ProblemSetIngest::SERVER_STAMPS))
      end

      it "keeps the concept reference closed before the answer only for a Guided section" do
        expect(architecture.reference_opens_before_answer?(stored)).to be(false)
        expect(architecture.reference_opens_before_answer?(independent)).to be(true)
      end

      it "asks for the section before it says whether the concept reference opens" do
        expect { architecture.reference_opens_before_answer? }.to raise_error(ArgumentError)
      end

      it "leaves a Guided section's reference out of what the learner may see, and keeps an Independent one's" do
        expect(architecture.visible(stored)).not_to include("reference")
        expect(architecture.visible(stored)).to include("options" => stored["options"], "parts" => stored["parts"])
        expect(architecture.visible(independent)).to include("reference" => independent["reference"])
      end

      it "hides from the judge exactly what it hides from the learner, plus the server stamps" do
        [ stored, independent ].each do |section|
          expect(architecture.judge_visible(section)).to eq(architecture.visible(section).except(*ProblemSetIngest::SERVER_STAMPS))
        end
      end

      it "gives the duck and the other pre-submission contexts no reference in either mode" do
        expect(SectionContext.render(stored)).not_to include(tagline)
        expect(SectionContext.render(independent)).not_to include(independent.dig("reference", "tagline"))
      end
    end

    it "asks for one written step per stated constraint" do
      guidance = architecture.generation_guidance(vocabulary: [ "x" ], label: "x", support_mode: "guided")

      expect(guidance).to include("one step for each constraint", "Each step is a short written answer")
      expect(guidance).not_to include("best_option")
    end

    it "asks each step what one constraint requires or rules out, and leaves weighing the options to the synthesis" do
      guidance = architecture.generation_guidance(vocabulary: [ "x" ], label: "x", support_mode: "guided")

      expect(guidance).to include("such as what one stated constraint requires or rules out.",
        "asking what that constraint requires or rules out, without walking through the options",
        "The synthesis is where the learner weighs the options against all the constraints")
      expect(guidance).not_to include("fare against")
    end
  end

  describe "the largest Guided day" do
    let(:user) { User.new(email: "largest-guided-day@example.com", skill_level: "junior", focus_areas: []) }

    def day(modes)
      render_generation_prompt(user, "ruby_rails", pattern: :pattern, third: :architecture, fourth: nil,
        daily_kinds: DailyKinds::DEFAULT, support_modes: modes)
    end

    it "grows by no more than each Guided kind's own guidance and schema fields" do
      independent = day("pattern" => "independent", "architecture" => "independent")
      guided = day("pattern" => "guided", "architecture" => "guided")
      added = [ pattern, architecture ].sum { |kind| kind.guided_generation_guidance.length + kind.guided_schema_fields.length }

      expect(independent).to eq(day({}))
      expect(guided.length - independent.length).to be_between(1, added)
    end
  end
  describe "Architecture's options rule" do
    must_hold = "a limit or guarantee the scenario says must hold"
    options_generation_line = %(- No "architecture" option breaks #{must_hold}. The options differ in how well each does ) +
      %(against the stated constraints and in their consequences, such as cost, latency, operational load or how they fail.)
    options_judge_line = "Reject as reasoning_failure when an offered option plainly cannot meet #{must_hold}, since the scenario " \
      "then decides the choice. Never reject an option for meeting one at a cost, or for faring badly against a stated fact that " \
      "sets no limit, such as today's latency or the team's size: weighing those is the intended tradeoff."

    def judge_prompt(kind, section) = SectionJudgePrompt.generate(kind: kind, section: section, rung: "junior", locked: false)[:prompt]

    def generation_text(kind, mode)
      user = User.new(email: "#{kind.key}-options-rule@example.com", skill_level: "junior", focus_areas: [])
      slot = kind == ExerciseSection::Pattern ? { pattern: :pattern, third: nil } : { pattern: nil, third: :architecture }
      render_generation_prompt(user, "ruby_rails", fourth: nil, **slot, daily_kinds: DailyKinds::DEFAULT,
        support_modes: { kind.key => mode }, only: kind)
    end

    it "names one must-hold phrase that both the generation and judge guidance read, in both modes" do
      expect(architecture::MUST_HOLD).to eq(must_hold)
      texts = %w[guided independent].map { |mode| architecture.generation_guidance(vocabulary: [ "x" ], label: "x", support_mode: mode) } +
        [ architecture.judge_guidance, architecture.guided_judge_guidance ]
      expect(texts).to all(include(architecture::MUST_HOLD))
    end

    it "asks that no option break a must-hold limit, in both modes, right after the options line" do
      %w[guided independent].each do |mode|
        guidance = architecture.generation_guidance(vocabulary: [ "x" ], label: "x", support_mode: mode).lines
        expect(guidance[1].chomp).to eq(options_generation_line)
        expect(guidance[0]).to include("Present 2-3 viable options")
        expect(generation_text(architecture, mode)).to include(options_generation_line)
      end
    end

    it "tells the judge to reject only an option that cannot meet a must-hold limit, in both modes" do
      stored = %w[guided independent].map do |mode|
        delivered(architecture, fixtures(architecture).const_get(mode.upcase).deep_dup, mode: mode)
      end

      stored.each { |section| expect(judge_prompt(architecture, section)).to include(options_judge_line) }
      expect(architecture.judge_guidance).to eq(options_judge_line)
      expect(architecture.guided_judge_guidance).to start_with("#{options_judge_line} #{architecture.guided_judge_line}")
    end

    it "leaves the rule out of every other kind's generation and judge prompts" do
      pattern_sections = %w[guided independent].map { |mode| delivered(pattern, fixtures(pattern).const_get(mode.upcase).deep_dup, mode: mode) }

      pattern_sections.each { |section| expect(judge_prompt(pattern, section)).not_to include(must_hold) }
      %w[guided independent].each { |mode| expect(generation_text(pattern, mode)).not_to include(must_hold) }
      (ExerciseSection.all - [ architecture ]).each do |kind|
        guidance = [ kind.judge_guidance, (kind.guided_judge_guidance if kind.respond_to?(:guided_judge_guidance)) ]
        expect(guidance.compact).to all(satisfy { |text| !text.include?(must_hold) })
      end
    end
  end
end
