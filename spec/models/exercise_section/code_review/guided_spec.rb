require "rails_helper"

RSpec.describe ExerciseSection::CodeReview::Guided do
  let(:kind) { ExerciseSection::CodeReview }
  let(:guided) { FakeService::CodeReview::GUIDED.deep_dup }
  let(:independent) { FakeService::CodeReview::INDEPENDENT.deep_dup }
  let(:stored_guided) { delivered(guided, mode: "guided") }
  let(:stored_independent) { delivered(independent, mode: "independent") }

  def ingest(section, mode:)
    ProblemSetIngest.call({ "code_review" => section.deep_dup }, language: "ruby_rails", expected_keys: [ "code_review" ],
      daily: DailyKinds::DEFAULT, pitched_at: { "code_review" => "junior" }, support_modes: ({ "code_review" => mode } if mode).to_h)
  end

  def delivered(section, mode:) = ingest(section, mode: mode).problem_set.fetch("code_review")

  def refusal_message(section, mode: "guided")
    ingest(section, mode: mode)
    nil
  rescue ProviderError::UnusableSectionError => error
    [ error.code, error.message ]
  end

  def code_review_mode(plan, rung: "junior")
    plan.select_delivery_variant(language: "ruby_rails", kind_rungs: Hash.new(rung)).support_modes.fetch("code_review")
  end

  describe "registration" do
    it "has Guided and Independent modes, but keeps Add and Setup's variant slot to review types" do
      expect(kind.support_variants.map(&:key)).to eq(%w[code_review_guided code_review_independent])
      expect(kind.addition_variants & kind.support_variants).to eq([])
      expect(kind.standing_variants & kind.support_variants).to eq([])
      expect(kind.support_choice_apart?).to be(true)
    end

    it "keeps the automatic roll's modes and the demand-supported modes one list" do
      every_mode = [ *DailyPlan::CODE_REVIEW_MODES, ExerciseSection::CodeReview::PrReview::MODE ]
      lists = {
        "DailyPlan::CODE_REVIEW_MODE_WEIGHTS" => DailyPlan::CODE_REVIEW_MODE_WEIGHTS.keys,
        "CodeReview.demand_supported?" => every_mode.select { |mode| kind.demand_supported?(stored_independent, mode: mode) }
      }

      lists.each { |name, modes| expect(modes).to match_array(%i[application_code test_file schema_review]), name }
    end

    it "offers Guided for every standing type, since Bug Hunt, the one type without steps, is never a standing type" do
      expect(kind.addition_variants - kind.standing_variants).to eq([ ExerciseSection::CodeReview::BugHunt ])
      expect(kind).not_to respond_to(:steps_built_types, :steps_built?, :stepped_format?, :stepped_roll)
      expect(described_class.const_defined?(:STEPPED_MODES)).to be(false)
    end

    it "defaults to Guided at junior until the passes in a row, by the shared rule" do
      passes = ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT

      expect(kind.default_support_mode("junior")).to eq("guided")
      expect(kind.default_support_mode("junior", guided_passes: passes)).to eq("independent")
      expect(kind.default_support_mode("mid_level")).to eq("independent")
    end

    it "takes three steps in a fixed order, a written one and then two choices, and a synthesis" do
      expect(kind.guided_steps).to have_attributes(noun: "review", part_count: 3..3, choices: true)
      expect(kind.guided_steps.step_order.map { |role| [ role.name, role.choice ] })
        .to eq([ [ "where", false ], [ "consequence", true ], [ "fix", true ] ])
    end
  end

  describe "each format's steps" do
    let(:multi_file) { kind.steps_for(file_range: 2..3) }

    it "gives one file the steps it always had" do
      expect(kind.steps_for(file_range: 1..1)).to eq(kind.guided_steps)
      expect(kind.steps_for_section(stored_guided)).to eq(kind.guided_steps)
    end

    it "gives several files the same step shape, worded for files, and reads a section's files to choose" do
      files_section = FakeService::MULTI_FILE_CODE_REVIEW.merge("support_mode" => "guided")

      expect(multi_file).to eq(kind.guided_steps.with(step_order: multi_file.step_order, fit_basis: multi_file.fit_basis,
                                                      miss_basis: multi_file.miss_basis))
      expect(multi_file.step_order.map { |role| [ role.name, role.choice ] }).to eq(kind.guided_steps.step_order.map { |role| [ role.name, role.choice ] })
      expect(multi_file.step_order.first.asks).to eq("which file or files hold the problem and where in them")
      expect(multi_file.step_order.drop(1)).to eq(kind.guided_steps.step_order.drop(1))
      expect([ multi_file.fit_basis, multi_file.miss_basis ])
        .to eq([ "the planted problem in how the files fit together", "to hold for the files shown" ])
      expect(kind.steps_for_section(files_section)).to eq(multi_file)
    end
  end

  describe "which formats can be guided" do
    it "guides every type the learner chose but Bug Hunt, which stays Independent" do
      chosen = ->(**format) { code_review_mode(plan_for(**format, variant_resolved: true, standing_support_modes: { "code_review" => "guided" })) }

      expect(%i[application_code test_file schema_review].map { |mode| chosen.call(code_review_mode: mode) }).to all(eq("guided"))
      expect(chosen.call(code_review_mode: :application_code, code_review_source: RealSource::APPLICATION_CODE.first)).to eq("guided")
      expect(chosen.call(code_review_mode: :test_file, code_review_files: :multi)).to eq("guided")
      expect(chosen.call(code_review_mode: :pr_review, code_review_files: :multi, pr_review_target: "flawed")).to eq("guided")
      expect(chosen.call(code_review_mode: :bug_hunt)).to eq("independent")
    end

    it "gives a junior's Add of PR Review Guided by the shared rule, and a mid-level Add Independent" do
      added = ->(rung) { code_review_mode(plan_for(code_review_mode: :pr_review, code_review_files: :multi, pr_review_target: "flawed", variant_resolved: true), rung: rung) }

      expect(added.call("junior")).to eq("guided")
      expect(added.call("mid_level")).to eq("independent")
    end

    it "finds Guided steps for every standing type's Guided plan, and none for Bug Hunt" do
      kind.standing_variants.each do |variant|
        plan = plan_for(**variant.plan_fields(roll_mode: -> { :application_code }, source_for: ->(_) { }, target: "flawed"), variant_resolved: true)
        range = kind.file_range(files: plan.code_review_files, rung: "mid_level", mode: plan.code_review_mode)

        expect(kind.guided_format?(plan: plan)).to be(true), variant.key
        expect(kind.steps_for(file_range: range)).to be_a(ExerciseSection::GuidedSteps::Config), variant.key
      end
      expect(kind.guided_format?(plan: plan_for(code_review_mode: :bug_hunt))).to be(false)
    end

    it "keeps a requested Guided mode off a Bug Hunt" do
      plan = plan_for(code_review_mode: :bug_hunt, variant_resolved: true, requested_support_modes: { "code_review" => "guided" })

      expect(code_review_mode(plan)).to eq("independent")
    end

    it "rolls a junior's Guided automatic day as an Independent one, so it can land PR Review with PR Review's steps" do
      allow(WeightedRoll).to receive(:pick).with(ExerciseSection::CodeReview::PrReview::SELECTION_WEIGHTS).and_return("flawed")

      plan = plan_for.select_delivery_variant(language: "ruby_rails", kind_rungs: Hash.new("junior"))
      range = kind.file_range(files: plan.code_review_files, rung: "junior", mode: plan.code_review_mode)

      expect(plan.support_modes).to include("code_review" => "guided")
      expect(plan).to have_attributes(code_review_mode: :pr_review, code_review_files: :multi, pr_review_target: "flawed")
      expect(range).to eq(ExerciseSection::CodeReview::PrReview::FILE_RANGE)
    end

    it "keeps a standing Guided choice's multi-file roll on an automatic day, with the steps worded for files" do
      plan = plan_for(code_review_files: :multi, standing_support_modes: { "code_review" => "guided" })
        .select_delivery_variant(language: "ruby_rails", kind_rungs: Hash.new("mid_level"))
      range = kind.file_range(files: plan.code_review_files, rung: "mid_level", mode: plan.code_review_mode)

      expect(plan.support_modes).to include("code_review" => "guided")
      expect(plan).to have_attributes(code_review_mode: :application_code, code_review_files: :multi, pr_review_target: nil)
      expect(kind.steps_for(file_range: range)).to eq(described_class::MULTI_FILE_STEPS)
    end

    it "leaves an Independent automatic day's roll as it was, PR Review included" do
      allow(WeightedRoll).to receive(:pick).with(ExerciseSection::CodeReview::PrReview::SELECTION_WEIGHTS).and_return("flawed")

      plan = plan_for(code_review_files: :multi).select_delivery_variant(language: "ruby_rails", kind_rungs: Hash.new("mid_level"))

      expect(plan.support_modes).to include("code_review" => "independent")
      expect(plan).to have_attributes(code_review_mode: :pr_review, pr_review_target: "flawed")
    end

    it "makes a targeted section Independent, as for every other kind" do
      plan = plan_for(reinforcement: [ { concept: "n_plus_one", bucket: "ruby_rails", tier: "standard", kind: "code_review" } ])

      expect(code_review_mode(plan)).to eq("independent")
    end

    it "follows a standing Independent choice at junior" do
      expect(code_review_mode(plan_for(standing_support_modes: { "code_review" => "independent" }))).to eq("independent")
    end
  end

  describe "the boundary" do
    it "stores an Independent section exactly as before, with only the mode stamped" do
      expect(stored_independent.except("support_mode", "pitched_at")).to eq(delivered(independent, mode: nil).except("pitched_at"))
      expect(stored_independent).to include("support_mode" => "independent")
      expect(stored_independent).not_to include("parts", "synthesis")
    end

    it "stores the steps with the synthesis last, and the step keys under answer_key beside the planted key" do
      expect(stored_guided["parts"].last).to eq("id" => "synthesis", "prompt" => guided["synthesis"])
      expect(stored_guided).to include("support_mode" => "guided")
      expect(stored_guided["answer_key"].keys).to eq(%w[issue why_it_matters fix parts])
      expect(stored_guided.dig("answer_key", "parts").keys).to eq(%w[part_2 part_3])
    end

    it "refuses a first step that offers options, and a later step that offers none" do
      chosen_first = guided.merge("parts" => [ guided["parts"][1], guided["parts"][0], guided["parts"][2] ])
      written_last = guided.merge("parts" => [ guided["parts"][0], guided["parts"][1], { "prompt" => "How would you fix it?" } ])

      expect(refusal_message(chosen_first))
        .to eq([ "code_review.parts_unusable", "No usable section left: Guided code_review has no usable steps and synthesis: step 1 offers options, and it must be a written answer" ])
      expect(refusal_message(written_last))
        .to eq([ "code_review.parts_unusable", "No usable section left: Guided code_review has no usable steps and synthesis: step 3 is a written answer, and it must offer options" ])
    end

    it "refuses more or fewer than three steps" do
      [ guided["parts"].first(2), guided["parts"] + [ guided["parts"].last ] ].each do |parts|
        expect(refusal_message(guided.merge("parts" => parts)).first).to eq("code_review.parts_unusable")
      end
    end

    it "refuses steps on a Bug Hunt, which is always Independent" do
      bug_hunt = { "purpose" => "Return the total.", "snippet" => "def total = 1", "concept" => "x" }.merge(guided.slice("parts", "synthesis"))

      expect { kind.reject_unusable!(bug_hunt, mode: :bug_hunt, support_mode: "independent") }
        .to raise_error(ProviderError::UnusableSectionError, /must not be broken into steps/)
    end
  end

  describe "what reaches the page and a provider before review" do
    it "keeps every key out of the visible section, the duck's context and the judge" do
      prompt = SectionJudgePrompt.generate(kind: kind, section: stored_guided, rung: "junior", locked: false)[:prompt]
      hidden = [ *guided["answer_key"].values, *guided["parts"].filter_map { |part| part["why"] } ]

      expect(kind.visible(stored_guided)).not_to include("answer_key")
      expect(SectionContext.render(stored_guided)).not_to include(*hidden)
      expect(prompt).to include(kind.guided_judge_task, kind.guided_judge_line, guided["parts"].first["prompt"])
      expect(prompt).not_to include("support_mode", *hidden)
    end

    it "judges an Independent section, a Bug Hunt and a multi-file section with the tasks they always had" do
      bug_hunt = { "purpose" => "Return the total.", "snippet" => "def total = 1", "support_mode" => "independent" }
      files = { "file_1_path" => "a.rb", "file_1_code" => "A", "support_mode" => "independent" }

      expect(kind.judge_task_for(stored_independent)).to eq(kind.judge_task)
      expect(kind.judge_guidance_for(stored_independent)).to eq(kind.judge_guidance)
      expect(kind.judge_task_for(bug_hunt)).to eq(ExerciseSection::CodeReview::BugHunt::Prompt::JUDGE_TASK)
      expect(kind.judge_guidance_for(bug_hunt)).to eq(ExerciseSection::CodeReview::BugHunt::Prompt::JUDGE_GUIDANCE)
      expect(kind.judge_task_for(files)).to eq(ExerciseSection::CodeReview::MultiFile::JUDGE_TASK)
      expect(kind.judge_guidance_for(files)).to eq(ExerciseSection::CodeReview::MultiFile::JUDGE_GUIDANCE)
      expect(kind.judge_guidance_for(stored_guided)).to eq(kind.guided_judge_guidance)
      expect(kind.guided_judge_guidance).to eq("#{kind.guided_judge_line} #{kind.guided_edit_line}")
    end

    context "with files" do
      let(:multi_file) { kind.steps_for(file_range: 2..2) }
      let(:raw_files) { FakeService::GUIDED_MULTI_FILE_CODE_REVIEW.deep_dup }
      let(:stored_files) do
        ProblemSetIngest.call({ "code_review" => raw_files.deep_dup }, language: "ruby_rails", expected_keys: [ "code_review" ],
          daily: DailyKinds::DEFAULT, pitched_at: { "code_review" => "mid_level" }, code_review_files: 2..2,
          support_modes: { "code_review" => "guided" }).problem_set.fetch("code_review")
      end

      it "judges a Guided section on the Guided task, with the files' guidance and then the Guided guidance worded for files" do
        expect(kind.judge_task_for(stored_files)).to eq(kind.guided_judge_task)
        expect(kind.judge_guidance_for(stored_files))
          .to eq("#{ExerciseSection::CodeReview::MultiFile::JUDGE_GUIDANCE} #{kind.guided_judge_guidance(multi_file)}")
        expect(kind.guided_judge_line(multi_file)).to include("defensible against the planted problem in how the files fit together",
                                                              "Steps 2 and 3 name the consequence and the fix by design, so only " \
                                                              "the scenario, question, teaching note and step 1 must not name where the issue is.")
        expect(kind.ships_unjudged?(stored_files)).to be(false)
      end

      it "shows the judge the steps and the numbered files, and no key" do
        prompt = SectionJudgePrompt.generate(kind: kind, section: stored_files, rung: "mid_level", locked: false)[:prompt]
        hidden = [ *raw_files["answer_key"].values_at("issue", "why_it_matters", "fix"), *raw_files["parts"].filter_map { |part| part["why"] } ]

        expect(prompt).to include(kind.guided_judge_task, raw_files["parts"].first["prompt"], "1 | class Customer < ApplicationRecord")
        expect(prompt).not_to include("support_mode", *hidden)
      end

      it "grades with the files' note followed by the Guided sentence worded for files, and an Independent section as before" do
        independent_files = stored_files.except("parts").merge("support_mode" => "independent")

        expect(kind.grading_note(section: stored_files, answer: ""))
          .to eq("#{ExerciseSection::CodeReview::MultiFile::GRADING_NOTE} #{kind.guided_grading_sentence(multi_file)}")
        expect(kind.grading_note(section: stored_files, answer: "")).to include("fails to hold for the files shown")
        expect(kind.grading_note(section: independent_files, answer: "")).to eq(ExerciseSection::CodeReview::MultiFile::GRADING_NOTE)
      end
    end

    it "tells the judge that steps 2 and 3 name the consequence and fix by design, and only step 1 must not name the issue" do
      line = kind.guided_judge_line

      expect(line).not_to include("add up to the whole review")
      expect(line).to include("Steps 2 and 3 name the consequence and the fix by design, so only the scenario, question, " \
                              "teaching note and step 1 must not name where the issue is.")
    end

    it "asks for steps only in Guided mode, leaving the Independent schema and guidance byte for byte" do
      schema = ->(mode) { kind.schema_fragment(label: "Ruby on Rails", support_mode: mode) }
      guidance = ->(mode) { kind.generation_guidance(vocabulary: [ "n_plus_one" ], label: "Ruby on Rails", support_mode: mode) }

      expect(schema.call("guided")).to include('"parts"', '"synthesis"', '"answer_key"')
      expect(schema.call("independent")).to eq(schema.call(nil))
      expect(schema.call("independent")).not_to include('"parts"', '"synthesis"')
      expect(guidance.call("guided")).to include(described_class::STEPS_LINE, "breaks the review into 3 steps",
                                                 "Step 1 is a written step asking where the problem is in the code; it never names, " \
                                                 "quotes or points at the line or construct that holds the issue, and never lists " \
                                                 "candidate issues.",
                                                 "Step 2 is a choice about what goes wrong because of the issue.",
                                                 "Step 3 is a choice about the fix.",
                                                 '- The "scenario", "question" and "teaching_note" never name, quote or point at the line ' \
                                                 "or construct that holds the issue, since step 1 asks the learner to find it.")
      expect(guidance.call("guided")).not_to include("step 1's \"prompt\"")
      expect(guidance.call("guided")).not_to include("chosen to fit this exercise", "must not add up")
      expect(schema.call("guided").scan(/"string — a (written|choice) step"/).flatten).to eq(%w[written choice choice])
      expect(guidance.call("independent")).to eq(guidance.call(nil))
    end

    it "asks a multi-file section for steps worded for files only in Guided mode, leaving the Independent prompt byte for byte" do
      options = { label: "Ruby on Rails", file_range: 2..3, rung: "senior" }
      schema = ->(mode) { kind.schema_fragment(**options, support_mode: mode) }
      guidance = ->(mode) { kind.generation_guidance(vocabulary: [ "n_plus_one" ], **options, support_mode: mode) }

      expect(schema.call("independent")).to eq(schema.call(nil))
      expect(guidance.call("independent")).to eq(guidance.call(nil))
      expect(schema.call("guided")).to include('"file_3_changed"', '"files":', '"evidence":')
      expect(schema.call("guided").scan(/"string — a (written|choice) step"/).flatten).to eq(%w[written choice choice])
      expect(schema.call("guided").index('"synthesis"')).to be < schema.call("guided").index('"answer_key"')
      expect(guidance.call("guided")).to start_with(guidance.call(nil))
      expect(guidance.call("guided")).to include(described_class::STEPS_LINE,
                                                 "Step 1 is a written step asking which file or files hold the problem and where " \
                                                 "in them; it never names, quotes or points at the file, line or construct that " \
                                                 "holds the issue, and never lists candidate issues.",
                                                 "the option that fits the planted problem in how the files fit together best",
                                                 '- The "scenario", "question" and "teaching_note" never name, quote or point at the ' \
                                                 "file, line or construct that holds the issue, since step 1 asks the learner to find it.")
      expect(guidance.call("guided")).not_to include("where the problem is in the code")
    end

    it "renders its Guided multi-file generation prompt exactly as recorded" do
      user = User.new(email: "code-review-guided-multi-file-snapshot@example.com", skill_level: "mid_level", focus_areas: [])
      text = render_generation_prompt(user, "ruby_rails", code_review_files: :multi, support_modes: { "code_review" => "guided" }, only: kind)

      expect(text).to include('"file_2_path"', "Step 1 is a written step asking which file or files hold the problem")
      expect_prompt_snapshot("generation_user__code_review__guided_multi_file", text)
    end

    it "renders its Guided generation prompt exactly as recorded" do
      user = User.new(email: "code-review-guided-snapshot@example.com", skill_level: "junior", focus_areas: [])
      text = render_generation_prompt(user, "ruby_rails", support_modes: { "code_review" => "guided" }, only: kind)

      expect_prompt_snapshot("generation_user__code_review__guided", text)
    end

    it "renders its Guided judge prompt exactly as recorded" do
      Kernel.srand(3)
      expect_prompt_snapshot("judge__code_review_guided__prompt",
        SectionJudgePrompt.generate(kind: kind, section: stored_guided, rung: "junior", locked: false)[:prompt])
    end
  end

  describe "grading" do
    it "grades a Guided answer step by step, with each keyed choice, and an Independent answer as written" do
      answer = StructuredAnswer.encode({ "part_1" => "The SUM-IN-LOOP call.", "part_2" => "a", "synthesis" => "The SYNTHESIS." }, stored_guided)
      context = kind.review_context(section: stored_guided, answer: answer, rating: "right_level")

      expect(context).to include("Support: Guided", "The SUM-IN-LOOP call.", "The SYNTHESIS.", "Their self-rating: right_level",
                                 guided["parts"][1]["why"])
      expect(kind.review_context(section: stored_independent, answer: "A plain answer.", rating: nil))
        .to eq(kind.review_context(section: independent, answer: "A plain answer.", rating: nil))
    end

    it "adds the guided sentence to the grading note only for a Guided section" do
      expect(kind.grading_note(section: stored_guided, answer: "")).to include(kind.guided_grading_sentence)
      expect(kind.grading_note(section: stored_independent, answer: "")).to eq(kind.grading_note(section: independent, answer: ""))
    end
  end

  describe "evidence" do
    def reviewed(section)
      exercise = DailyExercise.new(date: Date.current, language: "ruby_rails", generated_at: Time.current,
        problem_set: { "code_review" => section }, section_order: [ "code_review" ])
      DailyResponse.new(daily_exercise: exercise, date: Date.current, submitted_at: Time.current,
        answers: { "code_review" => "An answer of some length." }, concept_tags: { "code_review" => section["concept"] },
        section_ratings: { "code_review" => "right_level" },
        ai_review: { "code_review" => { "rating" => "solid", "correct" => "c", "rubric" => ReviewedSectionResults::RUBRIC_VERSION } })
    end

    it "supports no demand observation on a Guided section, and keeps it on an Independent one" do
      expect(kind.demand_supported?(stored_guided, mode: :application_code)).to be(false)
      expect(kind.demand_supported?(stored_independent, mode: :application_code)).to be(true)
    end

    it "holds no rung and feeds no level suggestion from a Guided section, as it does from an Independent one" do
      guided_response, independent_response = [ stored_guided, stored_independent ].map { |section| reviewed(section) }
      held = ->(response) { RungLedger.new([ response ]).held("n_plus_one", ConceptBucket.for("code_review", "ruby_rails")) }

      expect(kind.mastery_evidence?(stored_guided)).to be(false)
      expect([ held.call(guided_response), held.call(independent_response) ]).to eq([ nil, "junior" ])
      expect(ReviewedSectionResults.for(guided_response, require_rubric: true)).to eq([])
      expect(ReviewedSectionResults.for(independent_response, require_rubric: true).map(&:kind)).to eq([ "code_review" ])
    end
  end
end
