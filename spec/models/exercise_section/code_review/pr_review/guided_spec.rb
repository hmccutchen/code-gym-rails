require "rails_helper"

RSpec.describe ExerciseSection::CodeReview::PrReview::Guided do
  let(:kind) { ExerciseSection::CodeReview }
  let(:pr_review) { ExerciseSection::CodeReview::PrReview }

  def guidance(target, mode)
    kind.generation_guidance(vocabulary: [ "service_objects" ], label: "Ruby on Rails", mode: :pr_review, file_range: 2..2,
                             pr_review_target: target, support_mode: mode)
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
      expect(steps.step_order.first.rule).to include("reads the same whether or not anything blocks merging")
    end

    it "reads a PR Review section's steps before its files would make it multi-file" do
      section = FakeService::PrReview.section("flawed").merge("review_variant" => "pr_review", "support_mode" => "guided")

      expect(kind.steps_for_section(section)).to eq(described_class::STEPS)
      expect(kind.steps_for_section(FakeService::MULTI_FILE_CODE_REVIEW)).to eq(kind.steps_for(file_range: 2..2))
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
        "Step 2 is a choice about what goes wrong against the requirements, if anything.",
        "Step 3 is a choice about what the review should ask for.",
        described_class::STEPS_LINE,
        %(- Step 2 offers "Nothing: it meets every requirement" and step 3 offers "Approve: nothing blocks merging", each exactly once ) +
        %(and word for word. For this flawed target, each goes in its step's "other_options".)
      )
      expect(guidance("acceptable", "guided")).to include(%(For this acceptable target, each is its step's "best_option".))
      expect(guidance("flawed", "guided")).not_to include("the line or construct that holds the issue", '"teaching_note"')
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
end
