require "rails_helper"

RSpec.describe ExerciseSection::SystemDesign do
  let(:independent) { FakeService::SystemDesign::INDEPENDENT.deep_dup }
  let(:guided) { FakeService::SystemDesign::GUIDED.deep_dup }

  def ingest(section, mode:)
    ProblemSetIngest.call({ "system_design" => section.deep_dup }, language: "ruby_rails", expected_keys: [ "system_design" ],
      daily: DailyKinds::DEFAULT, pitched_at: { "system_design" => "junior" }, support_modes: ({ "system_design" => mode } if mode).to_h)
  end

  def delivered(section, mode:) = ingest(section, mode: mode).problem_set.fetch("system_design")

  def refusal(section, mode:)
    ingest(section, mode: mode)
  rescue ProviderError::UnusableSectionError => error
    error.code
  end

  def refusal_message(section, mode:)
    ingest(section, mode: mode)
  rescue ProviderError::UnusableSectionError => error
    error.message
  end

  describe "registration" do
    it "is offered in the third slot, appended so stored layouts keep their order" do
      expect(described_class.offered?).to be(true)
      expect(ExerciseSection.thirds.last).to eq(described_class)
    end

    it "offers its Guided and Independent variants in Add and Setup" do
      expect(described_class.addition_variants.map(&:key)).to eq(%w[system_design_guided system_design_independent])
      expect(described_class.standing_variants).to eq(described_class.addition_variants)
    end

    it "keeps the list of answer-key fields at two entries" do
      expect(described_class.answer_key_fields).to eq([ "answer_key" ])
      expect(ExerciseSection.all_answer_key_fields.size).to eq(2)
    end
  end

  describe "generation guidance" do
    it "states the requirement, constraint and reference design limits in both modes, under the boundary's own" do
      target = described_class.guided_steps.short_text_target
      reference_target = described_class::Generation::REFERENCE_DESIGN_TARGET
      line = %(- Keep each functional requirement and each constraint to #{target} characters or fewer, ) +
        %(and "reference_design" to #{reference_target} characters or fewer.)

      expect(described_class.guided_steps.short_text_length).to eq(described_class::MAX_SHORT_TEXT_LENGTH)
      expect(target).to be < described_class::MAX_SHORT_TEXT_LENGTH
      expect(reference_target).to eq((PlantedKey::MAX_LENGTH * described_class::Generation::REFERENCE_DESIGN_SHARE).floor)
      expect(reference_target).to be < PlantedKey::MAX_LENGTH
      %w[independent guided].each do |mode|
        expect(described_class.generation_guidance(vocabulary: [], support_mode: mode)).to include(line)
      end
    end

    it "states the constraint count as a firm rule in both modes, from the boundary's own range" do
      counts = described_class::CONSTRAINT_COUNT
      line = "- Write exactly #{counts.min} or #{counts.max} constraints, never more; " \
             "fold any further limit into one of them or into the scenario."

      expect(counts.size).to eq(2)
      %w[independent guided].each do |mode|
        expect(described_class.generation_guidance(vocabulary: [], support_mode: mode)).to include(line)
      end
    end
  end

  describe "the boundary" do
    it "accepts an Independent section and stamps its mode" do
      section = delivered(independent, mode: "independent")

      expect(section).to include("support_mode" => "independent", "pitched_at" => "junior")
      expect(section).not_to include("parts", "synthesis")
      expect(section["answer_key"].keys).to eq(%w[reference_design key_decisions])
    end

    it "holds a plan with no mode to the Independent shape and stamps nothing" do
      expect(delivered(independent, mode: nil)).not_to include("support_mode")
      expect(refusal(guided, mode: nil)).to eq("system_design.parts_unexpected")
    end

    it "refuses steps on an Independent section, so the design is never handed over" do
      expect(refusal(guided, mode: "independent")).to eq("system_design.parts_unexpected")
      expect(refusal(independent.merge("synthesis" => "Describe it."), mode: "independent")).to eq("system_design.parts_unexpected")
    end

    it "refuses a Guided section without usable steps and a synthesis" do
      [ independent,
        guided.merge("parts" => guided["parts"].first(2)),
        guided.except("synthesis"),
        guided.merge("parts" => [ *guided["parts"].first(2), { "prompt" => "Pick", "best_option" => "x", "other_options" => [], "why" => "y" } ]),
        guided.merge("parts" => [ *guided["parts"].first(2), { "prompt" => "Pick", "best_option" => "x", "other_options" => [ "y" ] } ]) ].each do |section|
        expect(refusal(section, mode: "guided")).to eq("system_design.parts_unusable")
      end
    end

    it "refuses unusable requirements, constraints or reference design" do
      expect(refusal(independent.merge("functional_requirements" => [ "One" ]), mode: "independent")).to eq("system_design.requirements_unusable")
      expect(refusal(independent.merge("constraints" => %w[a b c d]), mode: "independent")).to eq("system_design.constraints_unusable")
      expect(refusal(independent.merge("answer_key" => { "key_decisions" => [] }), mode: "independent")).to eq("system_design.answer_key_incomplete")
    end

    describe "naming the cause of a refusal without the draft's text" do
      short_limit = described_class::MAX_SHORT_TEXT_LENGTH
      key_limit = PlantedKey::MAX_LENGTH
      {
        "too few requirements" => [ ->(section) { section["functional_requirements"] = [ "One" ] },
          "System design has no usable functional_requirements: has 1 functional requirement, needs " \
          "#{described_class::REQUIREMENT_COUNT.min}-#{described_class::REQUIREMENT_COUNT.max}" ],
        "a requirement past the limit" => [ ->(section) { section["functional_requirements"][1] = "r" * (short_limit + 20) },
          "System design has no usable functional_requirements: functional requirement 2 runs #{short_limit + 20} characters, past #{short_limit}" ],
        "too many constraints" => [ ->(section) { section["constraints"] = %w[a b c d] },
          "System design has no usable constraints: has 4 constraints, needs " \
          "#{described_class::CONSTRAINT_COUNT.min}-#{described_class::CONSTRAINT_COUNT.max}" ],
        "constraints that are not a list" => [ ->(section) { section["constraints"] = "a, b" },
          "System design has no usable constraints: constraints is not a list" ],
        "a constraint past the limit" => [ ->(section) { section["constraints"][0] = "c" * (short_limit + 20) },
          "System design has no usable constraints: constraint 1 runs #{short_limit + 20} characters, past #{short_limit}" ],
        "a blank constraint" => [ ->(section) { section["constraints"][1] = "  " },
          "System design has no usable constraints: constraint 2 is missing" ],
        "a reference design past the limit" => [ ->(section) { section["answer_key"]["reference_design"] = "d" * (key_limit + 212) },
          "System design answer key has no usable reference_design: reference_design runs #{key_limit + 212} characters, past #{key_limit}" ],
        "a missing reference design" => [ ->(section) { section["answer_key"].delete("reference_design") },
          "System design answer key has no usable reference_design: reference_design is missing" ],
        "an answer key that is not an object" => [ ->(section) { section["answer_key"] = "a design" },
          "System design answer key has no usable reference_design: answer_key is not an object" ]
      }.each do |cause, (change, message)|
        it "names #{cause}" do
          expect(refusal_message(independent.tap { |raw| change.call(raw) }, mode: "independent")).to end_with(": #{message}")
        end
      end
    end

    short = "x" * (described_class::MAX_SHORT_TEXT_LENGTH + 1)
    keyed = "x" * (PlantedKey::MAX_LENGTH + 1)
    choice = ->(section, change) { section["parts"].first.merge!(change) }
    {
      "a requirement" => [ "independent", "requirements_unusable", ->(section) { section["functional_requirements"][0] = short } ],
      "a constraint" => [ "independent", "constraints_unusable", ->(section) { section["constraints"][0] = short } ],
      "the reference design" => [ "independent", "answer_key_incomplete", ->(section) { section["answer_key"]["reference_design"] = keyed } ],
      "a step prompt" => [ "guided", "parts_unusable", ->(section) { choice.call(section, "prompt" => short) } ],
      "the best option" => [ "guided", "parts_unusable", ->(section) { choice.call(section, "best_option" => short) } ],
      "another option" => [ "guided", "parts_unusable", ->(section) { choice.call(section, "other_options" => [ short ]) } ],
      "a step's why" => [ "guided", "parts_unusable", ->(section) { choice.call(section, "why" => keyed) } ],
      "the synthesis prompt" => [ "guided", "parts_unusable", ->(section) { section["synthesis"] = short } ]
    }.each do |field, (mode, code, lengthen)|
      it "refuses #{field} past its bound with #{code}" do
        section = (mode == "guided" ? guided : independent).tap { |raw| lengthen.call(raw) }

        expect(refusal(section, mode: mode)).to eq("system_design.#{code}")
      end
    end
  end

  describe "arranging a Guided section" do
    let(:section) { delivered(guided, mode: "guided") }

    it "moves each choice's best option into the answer key under the id its position gives it" do
      guided["parts"].each_with_index do |raw, index|
        part = section["parts"][index]
        expect(part.keys).to eq(raw.key?("best_option") ? %w[id prompt options] : %w[id prompt])
        next unless raw.key?("best_option")

        best = section.dig("answer_key", "parts", part["id"])
        expect(ExerciseSection::SystemDesign::Parts.read(section)[index].sample_text).to eq(raw["best_option"])
        expect(best["why"]).to eq(raw["why"])
        expect(part["options"].map { |option| option["text"] }).to match_array([ raw["best_option"], *raw["other_options"] ])
      end
    end

    it "stamps Guided exactly when it stores steps, so either test reads the same" do
      delivered_sections = [ section, delivered(independent, mode: "independent"), delivered(independent, mode: nil) ]

      expect(delivered_sections.map { |stored| [ stored["support_mode"] == "guided", ExerciseSection::SystemDesign::Parts.read(stored).any? ] })
        .to all(satisfy { |guided_stamp, steps| guided_stamp == steps })
    end

    it "ends with the synthesis as a written step" do
      expect(section["parts"].last).to eq("id" => "synthesis", "prompt" => guided["synthesis"])
      expect(section).not_to include("synthesis")
    end

    it "has an option id for the best option and every other option" do
      parts = ExerciseSection::SystemDesign::Parts

      expect(parts::CONFIG.option_ids.size).to eq(parts::OTHER_OPTION_COUNT.max + 1)
    end

    it "rolls the option order" do
      orders = Array.new(20) { delivered(guided, mode: "guided").dig("answer_key", "parts", "part_1", "best") }

      expect(orders.uniq).to contain_exactly("a", "b")
    end

    it "takes a structured answer checked against its steps, where all-blank is unanswered" do
      blank = StructuredAnswer.encode({ "part_1" => "", "synthesis" => " " }, section)
      partial = StructuredAnswer.encode({ "synthesis" => "A server-owned board." }, section)

      expect(DailyResponse.answered?("system_design", blank, section)).to be(false)
      expect(DailyResponse.answered?("system_design", partial, section)).to be(true)
      expect(described_class.decode_answer(StructuredAnswer.encode({ "part_1" => "z" }, section), section_data: section)).to be_nil
    end
  end

  describe "saving a full Guided answer" do
    def parts = ExerciseSection::SystemDesign::Parts

    let(:written_steps) do
      ids = Array.new(parts::PART_COUNT.max) { |index| "part_#{index + 1}" } + [ ExerciseSection::GuidedSteps::SYNTHESIS_ID ]
      { "support_mode" => "guided", "parts" => ids.map { |id| { "id" => id, "prompt" => "Say how #{id} works." } } }
    end
    let(:exercise) { instance_double(DailyExercise, problem_set: { "system_design" => written_steps }) }

    def full_answer(unit)
      text = (unit * parts::MAX_WRITTEN_LENGTH)[0, parts::MAX_WRITTEN_LENGTH]
      StructuredAnswer.encode(written_steps["parts"].to_h { |part| [ part["id"], text ] }, written_steps)
    end

    { "a letter" => "a", "a quote" => '"', "a control character" => "\u0001", "a character NFC triples" => "\u{FB2C}",
      "a newline before a combining mark" => "\ñ" }.each do |name, unit|
      it "keeps every step at its limit and the whole answer within the stored limit for #{name}" do
        saved = DailyResponse.normalize_answers({ "system_design" => full_answer(unit) }, exercise)

        expect(saved).to have_key("system_design")
        stored = saved.fetch("system_design")
        expect(stored.length).to be <= UserText::MAX_ANSWER_LENGTH
        next if stored.empty?

        decoded = StructuredAnswer.decode(stored, written_steps)
        expect(decoded.keys).to eq(written_steps["parts"].map { |part| part["id"] })
        expect(decoded.values).to all(satisfy { |answer| answer.length <= parts::MAX_WRITTEN_LENGTH && !answer.match?(UserText::STRIPPED) })
      end
    end

    it "clips each written step to the kind's limit after decoding" do
      long = StructuredAnswer.encode({ "part_1" => "a" * (parts::MAX_WRITTEN_LENGTH + 50) }, written_steps)

      stored = DailyResponse.normalize_answers({ "system_design" => long }, exercise).fetch("system_design")

      expect(StructuredAnswer.decode(stored, written_steps)).to eq("part_1" => "a" * parts::MAX_WRITTEN_LENGTH)
      expect(described_class.written_part_limit(written_steps)).to eq(parts::MAX_WRITTEN_LENGTH)
    end

    it "decodes the largest answer the page can send, each written character escaped as six" do
      page_worst = parts::MAX_WRITTEN_LENGTH * 6 * (parts::PART_COUNT.max + 1) + 1_000

      expect(page_worst).to be <= StructuredAnswer::MAX_ENCODED_LENGTH
    end

    it "refuses a structured answer longer than any page could send, before parsing it" do
      oversized = StructuredAnswer.encode({ "part_1" => "\u0001" * StructuredAnswer::MAX_ENCODED_LENGTH }, written_steps)

      expect(DailyResponse.normalize_answers({ "system_design" => oversized }, exercise)).not_to have_key("system_design")
      expect(StructuredAnswer.decode(oversized, written_steps)).to be_nil
    end

    it "clips a plain answer to the stored limit, as before" do
      plain = { "code_review" => "a" * (UserText::MAX_ANSWER_LENGTH + 10), "system_design" => "parts:#{'b' * UserText::MAX_ANSWER_LENGTH}" }
      without_steps = instance_double(DailyExercise, problem_set: { "system_design" => { "support_mode" => "independent" } })

      saved = DailyResponse.normalize_answers(plain, without_steps)

      expect(saved.values.map(&:length)).to eq([ UserText::MAX_ANSWER_LENGTH ] * 2)
    end

    it "clips Debugging's written steps through the same hook" do
      long = StructuredAnswer.encode({ "part_1" => "a" * UserText::MAX_ANSWER_LENGTH }, written_steps)

      decoded = StructuredAnswer.decode(ExerciseSection::Debugging.decode_answer(long, section_data: written_steps), written_steps)

      expect(decoded.fetch("part_1").length).to eq(ExerciseSection::Debugging.written_part_limit(written_steps))
      expect(ExerciseSection::Debugging.written_part_limit(written_steps)).to be < UserText::MAX_ANSWER_LENGTH / written_steps["parts"].size
    end
  end

  describe "what reaches a provider before review" do
    let(:section) { delivered(guided, mode: "guided") }

    it "gives the duck the requirements, constraints and steps, never the key or the mode" do
      context = SectionContext.render(section)

      expect(context).to include(guided["functional_requirements"].first, guided["constraints"].first, guided["parts"].first["prompt"],
                                 guided["parts"].first["best_option"], "Options: ")
      expect(context).not_to include(guided["parts"].first["why"], guided["answer_key"]["reference_design"], "guided", "answer_key")
    end

    it "judges each mode with its own guidance, never showing the key or the mode" do
      [ [ section, "steps add up to the whole design" ], [ delivered(independent, mode: "independent"), "names the parts" ] ].each do |judged, line|
        prompt = SectionJudgePrompt.generate(kind: described_class, section: judged, rung: "junior", locked: false)[:prompt]

        expect(prompt).to include(line, "underdetermined", "scope_mismatch")
        expect(prompt).not_to include("reference_design", "support_mode", "answer_key", guided["parts"].first["why"])
      end
    end
  end

  describe "grading" do
    it "grades against the requirements, with the reference as one viable design and each keyed option" do
      section = delivered(guided, mode: "guided")
      best = section.dig("answer_key", "parts", "part_1", "best")
      answer = StructuredAnswer.encode({ "part_1" => best, "synthesis" => "The server owns the cutoff." }, section)
      context = described_class.review_context(section: section, answer: answer, rating: "right_level")

      expect(context).to include("Support: Guided", "one viable design, not the only answer", guided["answer_key"]["reference_design"],
                                 "The sample design chose #{best.upcase}. Why: #{guided["parts"].first["why"]}", "Their choice: #{best.upcase}.",
                                 "The server owns the cutoff.", "Their self-rating: right_level")
      expect(described_class.grading_note(section: section, answer: answer)).to include("differing from the reference is never a miss")
    end

    it "counts a guided choice as a miss only when it fails a stated requirement or constraint" do
      section = delivered(guided, mode: "guided")
      note = described_class.grading_note(section: section, answer: "")

      expect(note).to include("the sample design's choice, not the only right answer",
                              "a miss only when the chosen option fails a stated requirement or constraint")
      expect(note).not_to include("other than the keyed one is a miss")
      expect(described_class.review_context(section: section, answer: "", rating: nil)).not_to include("fits best")
    end

    it "grades an Independent answer as written" do
      section = delivered(independent, mode: "independent")
      context = described_class.review_context(section: section, answer: "A job per event.", rating: nil)

      expect(context).to include("Support: Independent", "A job per event.", independent["functional_requirements"].first)
      expect(described_class.improved_code?).to be(false)
    end

    it "never offers a junior task the scale-heavy concepts, and offers every concept above junior" do
      scale = %w[load_growth migration_path consistency_requirements]
      offered = ->(rung) { ConceptVocabulary.selectable_for_section("system_design", "ruby_rails", rung: rung) }

      expect(described_class::JUNIOR_EXCLUDED_CONCEPTS).to match_array(scale)
      expect(offered.call("junior")).to eq(ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS - scale)
      expect(offered.call(nil)).to eq(ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS - scale)
      %w[mid_level senior principal_engineer].each { |rung| expect(offered.call(rung)).to eq(ConceptVocabulary::SYSTEM_DESIGN_CONCEPTS) }
    end

    it "pitches each rung with its own expectation" do
      expect(described_class.difficulty_definition(rung: "junior").to_s).to include("what each part is responsible for")
      expect(described_class.difficulty_definition(rung: "principal_engineer").to_s).to include("migration path")
    end
  end

  describe "findings" do
    let(:plan) do
      DailyPlan::Result.new(daily_kinds: [], rotation: nil, reinforcement: [], due_checks: [], established: [], **DailyPlan::NO_FOURTH_TRACK,
        code_review_gotcha: nil, featured_concept: nil, scenario_flavor: nil, shared_concept: nil, waiting_checks: [], size: nil,
        code_review_mode: nil, code_review_source: nil, code_review_files: nil, selected_kinds: [ described_class ])
    end

    it "hosts finding practice without reading the support mode, which a target later makes Independent" do
      [ {}, { "system_design" => "guided" }, { "system_design" => "independent" } ].each do |modes|
        expect(described_class.finding_host?(plan.with(support_modes: modes), files: 1..1)).to be(true)
      end
    end

    it "is a finding artifact in either mode once it holds its requirements and constraints" do
      expect(described_class.finding_artifact?(delivered(independent, mode: "independent"))).to be(true)
      expect(described_class.finding_artifact?(delivered(guided, mode: "guided"))).to be(true)
      expect(described_class.finding_artifact?(independent.except("constraints"))).to be(false)
      expect(described_class.finding_artifact?(independent.merge("functional_requirements" => "Mark the invoice paid."))).to be(false)
    end

    it "asks a short finding task for its requirements, constraints and the reference design its boundary needs" do
      expect(described_class.finding_shape).to eq("functional_requirements" => [ "string" ], "constraints" => [ "string" ],
        "answer_key" => { "reference_design" => "string" })
      expect(ExerciseSection.all.excluding(described_class).map(&:finding_shape)).to all(eq({}))
    end

    it "counts only an Independent section as a finding source, since Guided work is not normal-demand evidence" do
      expect(described_class.mastery_evidence?(delivered(guided, mode: "guided"))).to be(false)
      expect(described_class.mastery_evidence?(delivered(independent, mode: "independent"))).to be(true)
    end
  end

  describe "the generation prompt" do
    let(:user) { User.new(email: "system-design-snapshot@example.com", skill_level: "junior", focus_areas: []) }

    %w[guided independent].each do |mode|
      it "renders the #{mode} section exactly as recorded" do
        text = render_generation_prompt(user, "ruby_rails", third: :system_design, fourth: nil, pattern: nil,
          daily_kinds: DailyKinds::DEFAULT, support_modes: { "system_design" => mode }, only: described_class)

        expect_prompt_snapshot("generation_user__system_design__#{mode}", text)
      end
    end

    [ [ "REQUIREMENT_COUNT", (3..7), "3-7 functional requirements" ],
      [ "CONSTRAINT_COUNT", (1..4), "1-4 constraints" ],
      [ "KEY_DECISION_COUNT", (1..6), "lists 1-6 decisions" ] ].each do |name, range, wording|
      it "asks for the #{name} the boundary holds" do
        stub_const("#{described_class}::#{name}", range)

        expect(described_class.generation_guidance(vocabulary: [ "x" ])).to include(wording)
      end
    end

    it "keeps as many key decisions as the prompt asks for at most" do
      stub_const("#{described_class}::KEY_DECISION_COUNT", (1..2))
      section = delivered(independent.deep_merge("answer_key" => { "key_decisions" => %w[one two three] }), mode: "independent")

      expect(section.dig("answer_key", "key_decisions")).to eq(%w[one two])
    end

    it "asks for steps only in Guided mode" do
      schema = ->(mode) { described_class.schema_fragment(label: "x", support_mode: mode) }

      expect(schema.call("guided")).to include('"parts"', '"synthesis"')
      expect(schema.call("independent")).not_to include('"parts"', '"synthesis"')
      expect(schema.call(nil)).to eq(schema.call("independent"))
    end
  end
end
