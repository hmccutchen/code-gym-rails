require "rails_helper"

RSpec.describe ExerciseSection::CodeReview::PrReview::Guided do
  let(:kind) { ExerciseSection::CodeReview }
  let(:pr_review) { ExerciseSection::CodeReview::PrReview }

  def guidance(target, mode)
    kind.generation_guidance(vocabulary: [ "service_objects" ], label: "Ruby on Rails", mode: :pr_review, file_range: 2..2,
                             pr_review_target: target, support_mode: mode)
  end

  def ingest(section, target:, mode: "guided")
    ProblemSetIngest.call({ "code_review" => section.deep_dup }, language: "ruby_rails", expected_keys: [ "code_review" ],
      daily: DailyKinds::DEFAULT, code_review_mode: :pr_review, code_review_files: 2..2, pitched_at: { "code_review" => "mid_level" },
      pr_review_target: target, support_modes: { "code_review" => mode })
  end

  def stored(target) = ingest(FakeService::PrReview.section(target, guided: true), target: target).problem_set.fetch("code_review")

  def refusal(section, target:)
    ingest(section, target: target)
    nil
  rescue ProviderError::UnusableSectionError => error
    [ error.code, error.message ]
  end

  def with_step(section, number, **changes)
    section.deep_dup.tap { |copy| copy["parts"][number - 1].merge!(changes.transform_keys(&:to_s)) }
  end

  def schema(mode) = kind.schema_fragment(label: "Ruby on Rails", file_range: 2..2, mode: :pr_review, support_mode: mode)

  describe "the steps" do
    it "keeps Code Review's step shape, with its own wording for a change checked against its requirements" do
      steps = described_class::STEPS

      expect(steps).to eq(kind.guided_steps.with(step_order: steps.step_order, fit_basis: steps.fit_basis, miss_basis: steps.miss_basis))
      expect(steps.step_order.map { |role| [ role.name, role.choice ] }).to eq([ [ "where", false ], [ "consequence", true ], [ "fix", true ] ])
      expect(steps.step_order.map(&:asks)).to eq([ "whether anything blocks merging and, if so, where",
                                                   "what goes wrong against the requirements, if anything",
                                                   "what the review should ask for" ])
      expect(steps.step_order.map(&:rule)).to all(include("reads the same whether or not anything blocks merging"))
    end

    it "reads a PR Review section's steps before its files would make it multi-file" do
      section = FakeService::PrReview.section("flawed").merge("review_variant" => "pr_review", "support_mode" => "guided")

      expect(kind.steps_for_section(section)).to eq(described_class::STEPS)
      expect(kind.steps_for_section(FakeService::MULTI_FILE_CODE_REVIEW)).to eq(kind.steps_for(file_range: 2..2))
    end

    it "names the case whose best options are the fixed phrases, and it is one of PR Review's cases" do
      expect(described_class::ACCEPTABLE).to eq("acceptable")
      expect(pr_review::CASES).to include(described_class::ACCEPTABLE)
    end

    it "fixes one phrase for step 2 and one for step 3" do
      expect(described_class::FIXED_OPTIONS).to eq("consequence" => "Nothing: it meets every requirement",
                                                    "fix" => "Approve: nothing blocks merging")
      expect(described_class::FIXED_OPTIONS.keys).to eq(described_class::STEPS.step_order.select(&:choice).map(&:name))
    end
  end

  describe "generation" do
    it "asks for the steps only in Guided mode, leaving the Independent guidance and schema byte for byte" do
      expect(guidance("flawed", "independent")).to eq(guidance("flawed", nil))
      expect(schema("independent")).to eq(schema(nil))
      expect(schema("independent")).not_to include('"parts"', '"synthesis"')
    end

    it "adds the step lines after the PR Review guidance, with the fixed phrases placed by the target" do
      expect(guidance("flawed", "guided")).to start_with("#{guidance('flawed', nil)}\n")
      expect(guidance("flawed", "guided")).to include(
        "breaks the review into 3 steps",
        "Step 1 is a written step asking whether anything blocks merging and, if so, where; it reads the same whether or not " \
        "anything blocks merging, and never names, quotes or points at a file, line or construct.",
        "Step 2 is a choice about what goes wrong against the requirements, if anything; its prompt reads the same whether or not " \
        "anything blocks merging, and never names, quotes or points at a file, line or construct.",
        "Step 3 is a choice about what the review should ask for; its prompt reads the same whether or not " \
        "anything blocks merging, and never names, quotes or points at a file, line or construct.",
        described_class::STEPS_LINE,
        %(- Step 2 offers "Nothing: it meets every requirement" and step 3 offers "Approve: nothing blocks merging", each exactly once ) +
        %(and word for word. For this flawed target, each goes in its step's "other_options".)
      )
      expect(guidance("acceptable", "guided")).to include(%(For this acceptable target, each is its step's "best_option".))
      step_lines = guidance("flawed", "guided").delete_prefix(guidance("flawed", nil))
      expect(step_lines).not_to include("the line or construct that holds the issue", '"teaching_note"')
      expect(described_class::STEPS_LINE).to include(%("answer_key" still holds "case", "evidence", "reason" and "behavior"))
    end

    it "puts the steps and the synthesis in the schema before the key" do
      guided = schema("guided")

      expect(guided.scan(/"string — a (written|choice) step"/).flatten).to eq(%w[written choice choice])
      expect(guided.index('"synthesis"')).to be < guided.index('"answer_key"')
      expect(guided.sub(ExerciseSection::GuidedSteps::Generation.schema_fields(described_class::STEPS), "")).to eq(schema(nil))
    end

    it "renders its Guided PR Review generation prompt exactly as recorded" do
      user = User.new(email: "code-review-guided-pr-review-snapshot@example.com", skill_level: "mid_level", focus_areas: [])
      text = render_generation_prompt(user, "ruby_rails", code_review_mode: :pr_review, code_review_files: :multi, pr_review_target: "flawed",
                                      support_modes: { "code_review" => "guided" }, only: kind)

      expect(text).to include("- Private PR Review target: flawed.", "Step 1 is a written step asking whether anything blocks merging")
      expect_prompt_snapshot("generation_user__code_review__guided_pr_review", text)
    end
  end

  describe "the boundary" do
    let(:nothing_wrong) { described_class::FIXED_OPTIONS.fetch("consequence") }
    let(:approve) { described_class::FIXED_OPTIONS.fetch("fix") }
    let(:flawed) { FakeService::PrReview.section("flawed", guided: true) }
    let(:acceptable) { FakeService::PrReview.section("acceptable", guided: true) }

    it "stores a Guided PR Review of either case with its steps, the synthesis last and the step keys beside the PR key" do
      %w[acceptable flawed].each do |target|
        section = stored(target)

        expect(section).to include("support_mode" => "guided", "review_variant" => "pr_review")
        expect(section["parts"].map { |part| part["id"] }).to eq(%w[part_1 part_2 part_3 synthesis])
        expect(section["answer_key"].keys).to eq(%w[case reason behavior evidence parts])
        expect(PlantedKey.read(section).keys).to eq(%w[case reason behavior evidence])
        expect(section).not_to include("synthesis")
      end
    end

    it "keeps each fixed phrase as the best option exactly when nothing blocks merging" do
      { "acceptable" => true, "flawed" => false }.each do |target, best|
        section = stored(target)
        steps = ExerciseSection::GuidedSteps.read(section)

        expect([ steps[1].sample_text == nothing_wrong, steps[2].sample_text == approve ]).to eq([ best, best ])
        expect(steps[1].options.map { |option| option["text"] }).to include(nothing_wrong)
        expect(steps[2].options.map { |option| option["text"] }).to include(approve)
      end
    end

    it "still refuses steps on an Independent PR Review" do
      expect(refusal(flawed, target: "flawed").nil?).to be(true)
      expect { ingest(flawed, target: "flawed", mode: "independent") }
        .to raise_error(ProviderError::UnusableSectionError) { |error| expect(error.code).to eq("code_review.parts_unexpected") }
    end

    it "accepts a fixed phrase with whitespace around it" do
      section = with_step(flawed, 3, other_options: [ "  #{approve} ", "Comment: rename available? to open? before merging." ])

      expect(refusal(section, target: "flawed")).to be_nil
    end

    it "refuses a step that leaves its fixed phrase out, changes its wording or offers it twice" do
      missing = with_step(flawed, 2, other_options: [ "The availability check raises an error when the slot list is empty." ])
      reworded = with_step(flawed, 3, other_options: [ approve.downcase, "Comment: rename available? to open? before merging." ])
      twice = with_step(acceptable, 3, other_options: [ approve, "Comment: rename available? to open? before merging." ])

      expect(refusal(missing, target: "flawed"))
        .to eq([ "code_review.pr_review_steps_mismatch",
                 %(No usable section left: Guided PR Review step 2 offers "#{nothing_wrong}" 0 times, and it must offer it once) ])
      expect(refusal(reworded, target: "flawed").first).to eq("code_review.pr_review_steps_mismatch")
      expect(refusal(twice, target: "acceptable")).to eq(
        [ "code_review.pr_review_steps_mismatch",
          %(No usable section left: Guided PR Review step 3 offers "#{approve}" 2 times, and it must offer it once) ]
      )
    end

    it "refuses a fixed phrase that is the best option when something blocks merging, or not when nothing does" do
      swapped_flawed = with_step(flawed, 3, best_option: approve,
                                            other_options: [ FakeService::PrReview::STEP_OPTIONS.fetch("fix"), "Comment: rename it." ])
      swapped_acceptable = with_step(acceptable, 2, best_option: FakeService::PrReview::STEP_OPTIONS.fetch("consequence"),
                                                    other_options: [ nothing_wrong ])

      expect(refusal(swapped_flawed, target: "flawed")).to eq(
        [ "code_review.pr_review_steps_mismatch",
          %(No usable section left: Guided PR Review step 3 places "#{approve}" wrongly for the requested case) ]
      )
      expect(refusal(swapped_acceptable, target: "acceptable")).to eq(
        [ "code_review.pr_review_steps_mismatch",
          %(No usable section left: Guided PR Review step 2 places "#{nothing_wrong}" wrongly for the requested case) ]
      )
    end

    it "words every step refusal the same whichever case was requested" do
      described_class::FIXED_OPTIONS.each do |name, phrase|
        number = described_class.step_number(name)
        other = FakeService::PrReview::STEP_OPTIONS.fetch(name)
        cases = {
          "misplaced" => { "flawed" => with_step(flawed, number, best_option: phrase, other_options: [ other ]),
                           "acceptable" => with_step(acceptable, number, best_option: other, other_options: [ phrase ]) },
          "missing" => { "flawed" => with_step(flawed, number, other_options: [ "Something else." ]),
                         "acceptable" => with_step(acceptable, number, best_option: other, other_options: [ "Something else." ]) },
          "twice" => { "flawed" => with_step(flawed, number, other_options: [ phrase, phrase ]),
                       "acceptable" => with_step(acceptable, number, other_options: [ phrase, other ]) }
        }

        cases.each do |problem, by_target|
          messages = by_target.map { |target, section| refusal(section, target: target) }
          expect(messages.compact.size).to eq(2), "#{name} #{problem}"
          expect(messages.uniq.size).to eq(1), "#{name} #{problem}: #{messages.inspect}"
        end
      end
    end

    it "accepts the steps and synthesis as public context only on a Guided section" do
      input = flawed.except("answer_key")

      expect(pr_review.valid_context?(input, file_parts: kind::FILE_PARTS, guided: true)).to be(true)
      expect(pr_review.valid_context?(input, file_parts: kind::FILE_PARTS)).to be(false)
    end
  end

  describe "grading" do
    let(:grading) { pr_review::Grading }
    let(:guided) { stored("flawed") }
    let(:independent) { ingest(FakeService::PrReview.section("flawed"), target: "flawed", mode: "independent").problem_set.fetch("code_review") }
    let(:approve) { described_class::FIXED_OPTIONS.fetch("fix") }

    def answer_for(section)
      approve_id = ExerciseSection::GuidedSteps.read(section)[2].options.find { |option| option["text"] == approve }.fetch("id")
      StructuredAnswer.encode({ "part_1" => "The CALLER-BRANCH line.", "part_3" => approve_id, "synthesis" => "The SYNTHESIS." }, section)
    end

    it "can grade a Guided PR Review as it can an Independent one" do
      expect(grading.gradable?(guided, language: "ruby_rails")).to be(true)
      expect(grading.gradable?(independent, language: "ruby_rails")).to be(true)
      expect(grading.gradable?(guided.merge("support_mode" => "independent"), language: "ruby_rails")).to be(false)
    end

    it "gives the grader each step and the learner's answers in words with the rating, and no key" do
      public_section = ExerciseSection.section_without_answer_keys(guided)
      context = grading.public_context(section: public_section, answer: answer_for(guided), rating: "right_level")
      hidden = guided.dig("answer_key", "parts").values.map { |entry| entry["why"] }

      expect(context).to include("Step 1: #{guided['parts'][0]['prompt']}", "The CALLER-BRANCH line.", "Their choice: #{approve}",
                                 "Their choice: (none)", "The SYNTHESIS.", "Their self-rating: right_level")
      expect(context).not_to include(*hidden, "Answer key", guided.dig("answer_key", "reason"))
    end

    it "gives an Independent PR Review's context exactly as before" do
      expect(grading.public_context(section: independent, answer: "A plain review.", rating: nil))
        .to eq(grading.public_context(section: independent.except("support_mode"), answer: "A plain review.", rating: nil))
      expect(grading.public_context(section: independent, answer: "A plain review.", rating: nil)).to include("Their answer:\n<engineer_text>")
    end

    it "tells the grader what a step 3 choice means only for a Guided section" do
      line = %(In this Guided section, choosing "#{approve}" in step 3 is an approval, and choosing a step 3 option ) +
             "that names a blocker is a request for changes."

      expect(PrReviewPrompt.grading(key: "code_review", section: guided)).to include(line)
      expect(PrReviewPrompt.grading(key: "code_review", section: independent)).not_to include("Guided")
      expect(PrReviewPrompt.grading(key: "code_review", section: guided).sub(" #{line}", ""))
        .to eq(PrReviewPrompt.grading(key: "code_review", section: guided.merge("support_mode" => "independent")))
    end

    it "shows the sample choices after review only when the review carries a grade" do
      graded = grading.parse({ "ungradable" => false, "artifact_case" => "flawed", "assessment" => "sound", "rating" => "strong",
                               "comprehension" => "Traced.", "evidence" => "Cited.", "disposition" => "Asked for changes." }, section: guided)
      withheld = grading.parse(graded.merge("artifact_case" => "acceptable", "assessment" => "sound", "ungradable" => false), section: guided)
      ungradable = graded.slice(*grading::FEEDBACK_FIELDS).merge("ungradable" => true)

      expect(kind.samples_shown?(guided, graded)).to be(true)
      expect([ withheld, ungradable, grading.unavailable, grading.skipped ].map { |review| kind.samples_shown?(guided, review) })
        .to eq([ false ] * 4)
    end

    it "renders its Guided grading request exactly as recorded" do
      expect_prompt_snapshot("review__code_review_pr_review_guided__prompt", PrReviewPrompt.grading(key: "code_review", section: guided))
    end
  end

  describe "the judge" do
    let(:guided) { stored("flawed") }

    def judge_request(section) = SectionJudgePrompt.generate(kind: kind, section: section, rung: "mid_level", locked: false)

    it "shows the blind judge step 1 and the synthesis prompt after the artifact, and never the choice steps or a key" do
      prompt = judge_request(guided)[:prompt]
      choices = guided["parts"][1..2]
      hidden = [ *choices.map { |part| part["prompt"] }, *choices.flat_map { |part| part["options"].map { |option| option["text"] } },
                 *guided.dig("answer_key", "parts").values.map { |entry| entry["why"] }, guided.dig("answer_key", "reason") ]

      expect(prompt).to include("Step 1: #{guided['parts'][0]['prompt']}", "Synthesis: #{guided['parts'].last['prompt']}",
                                "Reject as reasoning_failure if either prompt hints whether the change is acceptable or flawed")
      expect(prompt.index("Step 1: ")).to be > prompt.index("1 | class BookingStatus")
      expect(prompt).not_to include(*hidden)
    end

    it "shows the judge each written step by the number its role holds, then the synthesis, as many as the block's wording counts" do
      prompt = judge_request(guided)[:prompt]
      steps = ExerciseSection::GuidedSteps.read(guided)
      written = described_class::STEP_ORDER.reject(&:choice).map do |role|
        number = described_class.step_number(role.name)
        "Step #{number}: #{steps.fetch(number - 1).prompt}"
      end
      lines = [ *written, "Synthesis: #{steps.last.prompt}" ]

      expect(prompt).to include("Their two written prompts:\n#{lines.join("\n")}\nReject as reasoning_failure")
      expect(lines.size).to eq(2)
    end

    it "keeps an Independent PR Review's judge request byte for byte" do
      independent = guided.except("parts").merge("support_mode" => "independent")

      expect(judge_request(guided)[:system]).to eq(judge_request(independent)[:system])
      expect(judge_request(guided)[:prompt]).to start_with(judge_request(independent)[:prompt])
      expect(judge_request(independent)[:prompt]).not_to include("Step 1")
    end

    it "renders its Guided judge prompt exactly as recorded" do
      expect_prompt_snapshot("judge__code_review_pr_review_guided__prompt", judge_request(guided)[:prompt])
    end
  end
end
