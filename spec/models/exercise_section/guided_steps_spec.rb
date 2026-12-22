require "rails_helper"

RSpec.describe ExerciseSection::GuidedSteps do
  let(:system_design) { ExerciseSection::SystemDesign }
  let(:written_only_config) do
    ExerciseSection::SystemDesign::Parts::CONFIG.with(noun: "plan", part_count: (2..3), choices: false,
                                                      fit_basis: "the constraints", miss_basis: "a stated constraint")
  end
  let(:written_only_kind) do
    config = written_only_config
    Class.new(ExerciseSection) do
      extend ExerciseSection::GuidedSteps::Kind

      define_singleton_method(:key) { "written_kind" }
      define_singleton_method(:guided_steps) { config }
    end
  end

  def choice_step(others: [ "A worse option." ])
    { "prompt" => "Pick one.", "best_option" => "The best option.", "other_options" => others, "why" => "It fits." }
  end

  def section(parts, synthesis: "Describe it all.")
    { "parts" => parts, "synthesis" => synthesis }
  end

  describe "System Design's settings" do
    let(:config) { ExerciseSection::SystemDesign::Parts::CONFIG }

    it "derives the option ids and the written limit from its counts" do
      expect(config.option_ids).to eq(%w[a b c])
      expect(config.max_written_length).to eq(StructuredAnswer.written_share(config.part_count.max + 1))
      expect(system_design.written_part_limit).to eq(config.max_written_length)
    end

    it "keeps the written limit stored sections and specs already name" do
      expect(ExerciseSection::SystemDesign::Parts::MAX_WRITTEN_LENGTH).to eq(config.max_written_length)
    end

    it "keeps the judge and grading lines word for word" do
      expect(system_design.guided_judge_task).to eq(
        "Answer each step of the design, choosing an option or writing a short answer, then describe the whole design in your own words.")
      expect(system_design.guided_judge_line).to eq(
        "Each choice step must offer one option that is defensible against the stated requirements and others a reasonable " \
        "engineer might pick that fit worse. Reject as reasoning_failure if an option is obviously wrong or absurd, or if the " \
        "steps add up to the whole design so the final synthesis needs no thought.")
      expect(system_design.guided_grading_sentence).to eq(
        "In a guided section, each keyed option is the sample design's choice, not the only right answer: a different choice " \
        "is a miss only when the chosen option fails a stated requirement or constraint. The synthesis must describe the " \
        "whole design in their own words.")
    end
  end

  describe "the Guided judge guidance's edit rule" do
    let(:limit) { ExerciseSection::MAX_TEACHING_NOTE_LENGTH }

    it "tells Architecture which prose it may reword, and to keep or reject when the issue is only in a step" do
      guided = { "support_mode" => "guided" }

      expect(ExerciseSection::Architecture.judge_guidance_for(guided)).to eq(
        "#{ExerciseSection::Architecture::OPTIONS_JUDGE_LINE} #{ExerciseSection::Architecture.guided_judge_line} When you edit, you may reword the title, scenario, question and " \
        "teaching note, keeping the teaching note to #{limit} characters or fewer; never change a step or the synthesis. " \
        "If an issue lies only in a step or the synthesis, keep or reject the section; never send an edit with empty fields.")
      expect(ExerciseSection::Architecture.judge_guidance_for({ "support_mode" => "independent" }))
        .to eq(ExerciseSection::Architecture::OPTIONS_JUDGE_LINE)
    end

    it "names the fields from the kind's prose fields" do
      expect(ExerciseSection::Pattern.guided_edit_line).to start_with(
        "When you edit, you may reword the title, why, scenario, question and teaching note, keeping")
      expect(written_only_kind.guided_edit_line).to include("may reword the title, scenario, question and teaching note,")
    end

    it "leaves System Design's Guided judge guidance word for word as it was" do
      expect(system_design.judge_guidance_for({ "support_mode" => "guided" })).to eq(
        "Solve it before judging: sketch a design from the stated requirements and constraints alone. Reject as underdetermined " \
        "if designing it means guessing at a requirement the section never states. Reject as scope_mismatch if the reasoning " \
        "it asks for does not match the level, such as a junior task that asks about scale. #{system_design.guided_judge_line} " \
        "When you edit, you may reword the title, scenario, question and teaching note; never change a requirement, a " \
        "constraint or a step.")
    end
  end

  describe ".usable?" do
    let(:config) { ExerciseSection::SystemDesign::Parts::CONFIG }
    let(:written) { { "prompt" => "Say how it works." } }

    it "holds the step count to the kind's range" do
      expect(described_class.usable?(section([ written ] * config.part_count.min), config)).to be(true)
      expect(described_class.usable?(section([ written ] * (config.part_count.min - 1)), config)).to be(false)
      expect(described_class.usable?(section([ written ] * (config.part_count.max + 1)), config)).to be(false)
    end

    it "holds a choice step's other options to the kind's range" do
      too_many = Array.new(config.other_option_count.max + 1) { |index| "Option #{index}." }

      expect(described_class.usable?(section([ choice_step, written, written ]), config)).to be(true)
      expect(described_class.usable?(section([ choice_step(others: too_many), written, written ]), config)).to be(false)
    end

    it "holds prompts to the kind's short text bound" do
      long = { "prompt" => "x" * (config.short_text_length + 1) }

      expect(described_class.usable?(section([ written, written, long ]), config)).to be(false)
      expect(described_class.usable?(section([ written ] * 3, synthesis: " "), config)).to be(false)
    end

    it "refuses any choice step when the kind allows only written steps" do
      written_only = section([ written, written ])

      expect(described_class.usable?(written_only, written_only_config)).to be(true)
      expect(described_class.usable?(section([ choice_step, written ]), written_only_config)).to be(false)
    end
  end

  describe ".unusable_reason" do
    let(:config) { ExerciseSection::SystemDesign::Parts::CONFIG }
    let(:written) { { "prompt" => "Say how it works." } }
    let(:short) { config.short_text_length }
    let(:counts) { "#{config.part_count.min}-#{config.part_count.max}" }
    let(:other_counts) { "#{config.other_option_count.min}-#{config.other_option_count.max}" }

    def over(limit) = "x" * (limit + 1)

    it "names nothing for a usable section" do
      expect(described_class.unusable_reason(section([ choice_step, written, written ]), config)).to be_nil
    end

    it "names the first failed check and the measured size against the limit" do
      too_many = Array.new(config.other_option_count.max + 1) { |index| "Option #{index}." }
      rows = {
        { "parts" => "steps", "synthesis" => "S." } => "parts is not a list",
        section([ written ] * (config.part_count.max + 1)) => "has #{config.part_count.max + 1} steps, needs #{counts}",
        section([ written ] * 3, synthesis: " ") => "synthesis is missing",
        section([ written ] * 3, synthesis: "  #{over(short)}  ") => "synthesis runs #{short + 1} characters, past #{short}",
        section([ written, "step", written ]) => "step 2 is not an object",
        section([ written, written, {} ]) => "step 3 prompt is missing",
        section([ written, { "prompt" => over(short) }, written ]) => "step 2 prompt runs #{short + 1} characters, past #{short}",
        section([ choice_step.merge("best_option" => nil), written, written ]) => "step 1 best option is missing",
        section([ choice_step.merge("why" => over(config.key_text_length)), written, written ]) =>
          "step 1 why runs #{config.key_text_length + 1} characters, past #{config.key_text_length}",
        section([ choice_step.merge("other_options" => "B."), written, written ]) => "step 1 other options is not a list",
        section([ choice_step(others: too_many), written, written ]) =>
          "step 1 has #{too_many.size} other options, needs #{other_counts}",
        section([ choice_step(others: [ "B.", over(short) ]), written, written ]) =>
          "step 1 other option 2 runs #{short + 1} characters, past #{short}",
        section([ written ] * (config.part_count.max + 1), synthesis: nil) =>
          "has #{config.part_count.max + 1} steps, needs #{counts}",
        section([ { "prompt" => over(short) }, choice_step(others: too_many), written ]) =>
          "step 1 prompt runs #{short + 1} characters, past #{short}"
      }

      rows.each do |raw, reason|
        expect(described_class.unusable_reason(raw, config)).to eq(reason)
        expect(described_class.usable?(raw, config)).to be(false)
      end
    end

    it "names a choice step in a kind without choices" do
      expect(described_class.unusable_reason(section([ written, written, choice_step ]), written_only_config))
        .to eq("step 3 offers options in a kind without choices")
    end

    it "holds a kind's fixed step order, naming the first step out of place" do
      order = [ described_class::Role.new(name: "where", choice: false, asks: "where it is"),
                described_class::Role.new(name: "fix", choice: true, asks: "the fix") ]
      ordered = config.with(part_count: 2..2, step_order: order)

      expect(described_class.unusable_reason(section([ written, choice_step ]), ordered)).to be_nil
      expect(described_class.unusable_reason(section([ choice_step, choice_step ]), ordered))
        .to eq("step 1 offers options, and it must be a written answer")
      expect(described_class.unusable_reason(section([ written, written ]), ordered))
        .to eq("step 2 is a written answer, and it must offer options")
    end
  end

  describe "Generation for a kind with a fixed step order" do
    let(:order) do
      [ described_class::Role.new(name: "where", choice: false, asks: "where it is", rule: "it never names the issue"),
        described_class::Role.new(name: "fix", choice: true, asks: "the fix") ]
    end
    let(:fixed) { ExerciseSection::SystemDesign::Parts::CONFIG.with(part_count: 2..2, step_order: order) }

    it "states the order in place of steps chosen to fit, and lets the steps add up to the whole" do
      text = described_class::Generation.guidance("kind", fixed)

      expect(text).not_to include("chosen to fit this exercise", "must not add up")
      expect(text).to include("- Write the 2 steps in this order. Step 1 is a written step asking where it is; it never names the issue. " \
                              "Step 2 is a choice about the fix.")
    end

    it "lists the schema's steps in the fixed order, the written step first" do
      schema = described_class::Generation.schema_fields(fixed)

      expect(schema.scan(/"string — a (written|choice) step"/).flatten).to eq(%w[written choice])
    end

    it "keeps the steps-add-up rejection out of the judge line" do
      kind = Class.new(ExerciseSection) do
        extend ExerciseSection::GuidedSteps::Kind
      end
      config = fixed
      kind.define_singleton_method(:guided_steps) { config }

      expect(kind.guided_judge_line).not_to include("add up")
      expect(kind.guided_judge_line).to include("Reject as reasoning_failure if an option is obviously wrong or absurd.")
    end
  end

  describe ".arrange!" do
    it "names options by the position the injected shuffle gives them and keys the best one" do
      raw = section([ choice_step(others: [ "First worse.", "Second worse." ]), { "prompt" => " Write it. " } ])
      described_class.arrange!(raw, ExerciseSection::SystemDesign::Parts::CONFIG, shuffle: ->(texts) { texts.reverse })

      expect(raw["parts"].first["options"].map { |option| option["text"] })
        .to eq([ "Second worse.", "First worse.", "The best option." ])
      expect(raw["answer_key"]).to eq("parts" => { "part_1" => { "best" => "c", "why" => "It fits." } })
      expect(raw["parts"].drop(1)).to eq([ { "id" => "part_2", "prompt" => "Write it." },
                                           { "id" => "synthesis", "prompt" => "Describe it all." } ])
      expect(raw).not_to include("synthesis")
    end
  end

  describe "Kind#arrange_guided_steps!" do
    let(:choice_kind) do
      config = ExerciseSection::SystemDesign::Parts::CONFIG.with(noun: "plan")
      Class.new(ExerciseSection) do
        extend ExerciseSection::GuidedSteps::Kind

        define_singleton_method(:key) { "choice_kind" }
        define_singleton_method(:guided_steps) { config }
      end
    end

    def guided_section
      section([ choice_step(others: [ "First worse.", "Second worse." ]), { "prompt" => "Write it." }, choice_step ])
        .merge("support_mode" => "guided")
    end

    it "stores each choice's key under the answer key itself, for System Design and for a kind that stores nothing" do
      [ system_design, choice_kind ].each do |kind|
        arranged = guided_section
        kind.arrange_guided_steps!(arranged, shuffle: ->(texts) { texts.reverse })
        steps = described_class.read(arranged)

        expect(steps.map(&:key)).to eq([ { "best" => "c", "why" => "It fits." }, nil, { "best" => "b", "why" => "It fits." }, nil ]), kind.key
        expect(steps.select(&:choice?).map(&:sample_text)).to eq([ "The best option." ] * 2), kind.key
        expect(arranged[described_class::ANSWER_KEY_FIELD]).to include(described_class::KEY_FIELD => { "part_1" => steps[0].key, "part_3" => steps[2].key })
      end
    end

    it "keeps which option is best, and why, out of the public steps" do
      [ system_design, choice_kind ].each do |kind|
        arranged = guided_section
        kind.arrange_guided_steps!(arranged)
        key = arranged[described_class::ANSWER_KEY_FIELD]

        expect(key).to be_a(Hash), "#{kind.key} stored no answer key"
        expect(key.to_json).to include("It fits.")
        expect(arranged.except(described_class::ANSWER_KEY_FIELD).to_json).not_to include("It fits.", "\"best", "\"why")
        expect(arranged["parts"].flat_map(&:keys).uniq).to match_array(%w[id prompt options])
      end
    end

    it "stores the kind's own built key entries beside the step keys, and nothing the provider sent" do
      arranged = guided_section.merge("answer_key" => { "planted" => "By the provider." })
      choice_kind.arrange_guided_steps!(arranged, key: { "reference_design" => "One service." })

      expect(arranged["answer_key"].keys).to eq(%w[reference_design parts])
      expect(arranged["answer_key"]).to include("reference_design" => "One service.")
      expect(arranged["answer_key"]["parts"].keys).to eq(%w[part_1 part_3])
    end

    describe "for a kind that plants a key" do
      let(:planted_kind) do
        config = ExerciseSection::SystemDesign::Parts::CONFIG.with(noun: "review")
        Class.new(ExerciseSection) do
          extend PlantedKey::Kind
          extend ExerciseSection::GuidedSteps::Kind

          define_singleton_method(:key) { "planted_kind" }
          define_singleton_method(:guided_steps) { config }
        end
      end
      let(:planted) { { "issue" => "The loop queries each row.", "why_it_matters" => "It slows the page.", "fix" => "Preload." } }

      it "adds the step keys beside the cleaned planted key" do
        arranged = guided_section.merge("answer_key" => planted)
        planted_kind.arrange_guided_steps!(arranged, shuffle: ->(texts) { texts.reverse })

        expect(arranged["answer_key"].keys).to eq(%w[issue why_it_matters fix parts])
        expect(arranged["answer_key"]).to include(planted)
        expect(arranged["answer_key"]["parts"].keys).to eq(%w[part_1 part_3])
      end

      it "keeps the planted key on a section with no steps, and stores none when ingest dropped it" do
        independent = { "answer_key" => planted }
        planted_kind.arrange_guided_steps!(independent)
        expect(independent["answer_key"]).to eq(planted)

        dropped = guided_section
        planted_kind.arrange_guided_steps!(dropped)
        expect(dropped["answer_key"].keys).to eq(%w[parts])
      end
    end
  end

  describe "System Design's stored answer key" do
    let(:provider_key) { { "reference_design" => " One service owns orders. ", "key_decisions" => [ " Queue the email. " ], "extra" => "dropped" } }

    def arranged(fields, support_mode:)
      fields.merge("answer_key" => provider_key.dup).tap { |data| system_design.arrange!(data, support_mode: support_mode) }
    end

    it "holds the reference, the decisions and each choice's key on a Guided section with choices" do
      data = arranged(section([ choice_step, { "prompt" => "Write it." }, choice_step ]), support_mode: "guided")
      best = data["parts"].select { |part| part.key?("options") }.to_h do |part|
        [ part["id"], part["options"].find { |option| option["text"] == "The best option." }.fetch("id") ]
      end

      expect(data["answer_key"]).to eq(
        "reference_design" => "One service owns orders.", "key_decisions" => [ "Queue the email." ],
        "parts" => { "part_1" => { "best" => best.fetch("part_1"), "why" => "It fits." },
                     "part_3" => { "best" => best.fetch("part_3"), "why" => "It fits." } })
    end

    it "holds an empty step key on a Guided section with written steps only" do
      data = arranged(section([ { "prompt" => "A." } ] * 3), support_mode: "guided")

      expect(data["answer_key"]).to eq("reference_design" => "One service owns orders.", "key_decisions" => [ "Queue the email." ], "parts" => {})
    end

    it "holds no step key on an Independent section" do
      data = arranged({ "question" => "Design it." }, support_mode: "independent")

      expect(data["answer_key"]).to eq("reference_design" => "One service owns orders.", "key_decisions" => [ "Queue the email." ])
      expect(data).not_to include("parts", "synthesis")
    end
  end

  describe "a kind with written steps only" do
    it "leaves every line about options out of its prompt text" do
      texts = [ written_only_kind.guided_generation_guidance, written_only_kind.guided_schema_fields,
                written_only_kind.guided_judge_task, written_only_kind.guided_judge_line, written_only_kind.guided_grading_sentence ]

      expect(texts.join("\n")).not_to match(/option|choice/i)
      expect(written_only_kind.guided_generation_guidance).to include("This written_kind section is GUIDED", "into 2-3 steps")
      expect(written_only_kind.guided_grading_sentence).to eq("The synthesis must describe the whole plan in their own words.")
    end

    it "names the refusal for steps on an Independent section and for unusable steps on a Guided one" do
      written = section([ { "prompt" => "A." } ] * 2)

      expect(written_only_kind.guided_parts_refusal(written, "independent")).to eq("parts_unexpected")
      expect(written_only_kind.guided_parts_refusal({ "question" => "Q" }, "independent")).to be_nil
      expect(written_only_kind.guided_parts_refusal(section([ choice_step, { "prompt" => "A." } ]), "guided")).to eq("parts_unusable")
      expect(written_only_kind.guided_parts_refusal(written, "guided")).to be_nil
    end
  end

  describe "the generation guidance's length limits" do
    guided_kinds = ExerciseSection.all.select { |kind| kind.singleton_class.include?(ExerciseSection::GuidedSteps::Kind) }

    [ ExerciseSection::SystemDesign, ExerciseSection::Pattern ].each do |kind|
      it "asks #{kind.key} for each step, option and synthesis at its target length, and each why at its limit" do
        config = kind.guided_steps

        expect(kind.guided_generation_guidance).to include(
          %(- Keep "synthesis" and each step's "prompt", "best_option" and each of its "other_options" to ) +
            %(#{config.short_text_target} characters or fewer, and each "why" to #{config.key_text_length} characters or fewer.))
      end
    end

    it "asks a kind with written steps only for each step and the synthesis at its target length" do
      expect(ExerciseSection::Architecture.guided_generation_guidance).to include(
        %(- Keep "synthesis" and each step's "prompt" to #{ExerciseSection::Architecture.guided_steps.short_text_target} characters or fewer.))
      expect(written_only_kind.guided_generation_guidance).to include(
        %(- Keep "synthesis" and each step's "prompt" to #{written_only_config.short_text_target} characters or fewer.))
    end

    it "asks every Guided kind for a target below the limit its boundary still allows" do
      expect(guided_kinds.map(&:key)).to contain_exactly("code_review", "pattern", "architecture", "system_design")

      guided_kinds.each do |kind|
        config = kind.guided_steps
        written = { "prompt" => "Say how it works." }
        steps = config.step_order&.map { |role| role.choice ? choice_step : written } || ([ written ] * config.part_count.min)

        expect(config.short_text_target).to be < config.short_text_length
        expect(kind.guided_generation_guidance).not_to include("#{config.short_text_length} characters")
        expect(described_class.usable?(section(steps, synthesis: "x" * config.short_text_length), config)).to be(true)
        expect(described_class.usable?(section(steps, synthesis: "x" * (config.short_text_length + 1)), config)).to be(false)
      end
    end
  end

  describe ".reveal" do
    let(:held_config) { ExerciseSection::CodeReview.guided_steps }
    let(:stored) do
      ProblemSetIngest.call({ "code_review" => FakeService::CodeReview::GUIDED.deep_dup }, language: "ruby_rails",
        expected_keys: [ "code_review" ], daily: DailyKinds::DEFAULT, pitched_at: { "code_review" => "junior" },
        support_modes: { "code_review" => "guided" }).problem_set.fetch("code_review")
    end
    let(:later) { %w[part_2 part_3] }

    def answer_with(first) = StructuredAnswer.encode({ "part_1" => first, "part_2" => "a" }, stored)

    [
      [ "a kind that holds nothing back", -> { [ stored, nil, ExerciseSection::Pattern.guided_steps ] }, nil, [], [] ],
      [ "a section with no steps", -> { [ stored.except("parts"), nil, held_config ] }, nil, [], [] ],
      [ "a section that is not an object", -> { [ "not a section", nil, held_config ] }, nil, [], [] ],
      [ "no saved answer to step 1", -> { [ stored, nil, held_config ] }, "part_1", %w[part_2 part_3], %w[part_2 part_3] ],
      [ "a blank step 1", -> { [ stored, answer_with(""), held_config ] }, "part_1", %w[part_2 part_3], %w[part_2 part_3] ],
      [ "a whitespace-only step 1", -> { [ stored, answer_with("   "), held_config ] }, "part_1", %w[part_2 part_3], %w[part_2 part_3] ],
      [ "an answered step 1", -> { [ stored, answer_with("The sum call."), held_config ] }, "part_1", %w[part_2 part_3], [] ]
    ].each do |label, inputs, lead, holdable, held|
      it "for #{label}, leads with #{lead.inspect}, may hold #{holdable.inspect} and holds #{held.inspect}" do
        reveal = described_class.reveal(*instance_exec(&inputs))

        expect([ reveal.lead_id, reveal.holdable_ids, reveal.held_ids, reveal.held? ]).to eq([ lead, holdable, held, held.any? ])
      end
    end

    it "never holds the synthesis back" do
      expect(stored["parts"].map { |part| part["id"] }).to eq(%w[part_1 part_2 part_3 synthesis])
      expect(described_class.reveal(stored, nil, held_config).holdable_ids).not_to include(described_class::SYNTHESIS_ID)
    end

    it "drops only the held steps from what .visible shows" do
      expect(described_class.visible(stored, nil, held_config)["parts"].map { |part| part["id"] }).to eq(%w[part_1 synthesis])
      expect(described_class.visible(stored, answer_with("The sum call."), held_config)).to eq(stored)
    end

    it "shows every step of a Guided section of a kind that doesn't hold steps back" do
      expect(ExerciseSection::Pattern.guided_steps.reveal_after_first).to be(false)
      pattern = { "parts" => stored["parts"], "support_mode" => "guided" }

      expect(ExerciseSection::Pattern.visible(pattern, answer: nil)["parts"]).to eq(stored["parts"])
    end
  end
end
