require "rails_helper"

RSpec.describe ExerciseSection::Debugging do
  let(:case_file) { FakeService::Debugging::DUPLICATE_CHARGE.deep_dup }
  let(:stages) { described_class::Stages }

  def ingest(section, mode: nil)
    ProblemSetIngest.call({ "debugging" => section.deep_dup }, language: "ruby_rails", expected_keys: [ "debugging" ],
      daily: [ described_class ], pitched_at: { "debugging" => "mid_level" }, support_modes: ({ "debugging" => mode } if mode).to_h)
  end

  def delivered(section = case_file, mode: nil) = ingest(section, mode: mode).problem_set.fetch("debugging")

  def refusal(section, mode: nil)
    ingest(section, mode: mode)
    nil
  rescue ProviderError::UnusableSectionError => error
    error.code
  end

  describe "registration" do
    it "is offered in the fourth slot, appended so stored layouts keep their order" do
      expect(described_class.offered?).to be(true)
      expect(ExerciseSection.fourths.last).to eq(described_class)
    end

    it "offers its Guided and Independent variants in Add and Setup" do
      expect(described_class.addition_variants.map(&:key)).to eq(%w[debugging_guided debugging_independent])
      expect(described_class.standing_variants).to eq(described_class.addition_variants)
    end

    it "keeps every hidden stage under answer_key, so the list of answer-key fields stays at two entries" do
      expect(described_class.answer_key_fields).to eq([ "answer_key" ])
      expect(ExerciseSection.all_answer_key_fields.size).to eq(2)
    end

    it "hides its concept and glossary before submission, since the concept names the cause" do
      expect(described_class.concept_shown_before_submission?(case_file)).to be(false)
      expect(described_class.glossary_shown_before_submission?).to be(false)
      expect(described_class.reference_opens_before_answer?(case_file)).to be(false)
    end

    it "uses no parts field, so SectionContext never reads a case as System Design steps" do
      expect(delivered.keys).not_to include("parts")
    end
  end

  describe "the boundary" do
    it "accepts a full case and keeps the hidden stages and the key under answer_key" do
      section = delivered

      expect(section["symptom"]).to eq(case_file["symptom"])
      expect(section["answer_key"].keys).to eq(%w[stages causes causal_chain alternatives discriminating_observations])
      expect(section["answer_key"]["stages"].size).to eq(2)
      expect(section["pitched_at"]).to eq("mid_level")
    end

    it "accepts a case with one later stage" do
      expect(stages.count(delivered(FakeService::Debugging::TIME_ZONE_TEST))).to eq(2)
    end

    {
      "no symptom" => [ "symptom_unusable", ->(s) { s.delete("symptom") } ],
      "a symptom past its bound" => [ "symptom_unusable", ->(s) { s["symptom"] = "x" * (described_class::MAX_EVIDENCE_LENGTH + 1) } ],
      "no later stage" => [ "stages_unusable", ->(s) { s["answer_key"]["stages"] = [] } ],
      "too many later stages" => [ "stages_unusable", ->(s) { s["answer_key"]["stages"] *= 2 } ],
      "a stage without evidence" => [ "stages_unusable", ->(s) { s["answer_key"]["stages"][0].delete("evidence") } ],
      "a stage prompt past its bound" => [ "stages_unusable",
                                           ->(s) { s["answer_key"]["stages"][0]["prompt"] = "x" * (described_class::MAX_SHORT_TEXT_LENGTH + 1) } ],
      "evidence past its bound" => [ "stages_unusable",
                                     ->(s) { s["answer_key"]["stages"][1]["evidence"] = "x" * (described_class::MAX_EVIDENCE_LENGTH + 1) } ],
      "no answer key" => [ "stages_unusable", ->(s) { s.delete("answer_key") } ],
      "no stage 1 question" => [ "stages_unusable", ->(s) { s.delete("question") } ],
      "a blank stage 1 question" => [ "stages_unusable", ->(s) { s["question"] = "   " } ],
      "no causes" => [ "answer_key_incomplete", ->(s) { s["answer_key"]["causes"] = [] } ],
      "a one-step chain" => [ "answer_key_incomplete", ->(s) { s["answer_key"]["causal_chain"] = [ "one" ] } ],
      "no alternative" => [ "answer_key_incomplete", ->(s) { s["answer_key"].delete("alternatives") } ],
      "an observation sent as a string" => [ "answer_key_incomplete", ->(s) { s["answer_key"]["discriminating_observations"] = "one" } ],
      "an alternative past its bound" => [ "answer_key_incomplete",
                                           ->(s) { s["answer_key"]["alternatives"] = [ "x" * (described_class::MAX_SHORT_TEXT_LENGTH + 1) ] } ]
    }.each do |name, (code, change)|
      it "refuses #{name} with #{code}" do
        broken = case_file.deep_dup.tap { |section| change.call(section) }

        expect(refusal(broken)).to eq("debugging.#{code}")
      end
    end

    describe "stages the provider wrote as if frozen or revealed" do
      include AuthHelpers

      let(:planted) do
        case_file.merge("frozen_stages" => [ { "answer" => "written by the provider", "frozen_at" => "2026-12-10T10:00:00Z" } ],
                        "revealed_stages" => [ { "number" => 2, "prompt" => "planted", "evidence" => "planted" } ])
      end

      it "drops them, so neither reaches the page or reads as the engineer's answer" do
        section = delivered(planted)

        expect(section.keys).not_to include(stages::FROZEN_FIELD, stages::REVEALED_FIELD)
        expect(DailyResponse.answered?("debugging", "", section)).to be(false)
      end

      it "leaves an untouched response unanswered" do
        user = create_fake_provider_user
        exercise = DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
                                         section_order: %w[debugging], problem_set: { "debugging" => delivered(planted) })
        row = user.daily_responses.create!(daily_exercise: exercise, date: exercise.date)

        expect(row.answered?("debugging")).to be(false)
      end
    end

    it "names the stage 1 question in the retry line for unusable stages" do
      expect(GenerationPrompt::RetryReasons.line("debugging.stages_unusable")).to include("stage 1 question")
    end

    it "bounds each key list by the count its table names, and lists the key in that order" do
      expect(described_class::KEY_LISTS).to eq(described_class::KEY_LIST_COUNTS.keys)
      described_class::KEY_LIST_COUNTS.each do |field, count|
        too_many = case_file.deep_dup.tap { |section| section["answer_key"][field] = [ "x" ] * (count.max + 1) }
        expect(refusal(too_many)).to eq("debugging.answer_key_incomplete"), field
      end
    end

    it "has a retry line for every refusal code" do
      described_class.refusal_codes.each do |code|
        expect(GenerationPrompt::RetryReasons.line("debugging.#{code}")).to be_present
      end
    end
  end

  describe "the stages and the projection" do
    let(:section) { delivered }

    it "reads stage 1 from the public fields and the later stages from the key" do
      read = stages.all(section)

      expect(read.map(&:number)).to eq([ 1, 2, 3 ])
      expect(read.first.prompt).to eq(case_file["question"])
      expect(read.second.evidence).to eq(case_file["answer_key"]["stages"].first["evidence"])
    end

    it "shows only the public fields through stage 1, and each later stage once it is reached" do
      first = described_class.visible(section, through: 1)
      expect(first).not_to include("answer_key")
      expect(first["revealed_stages"]).to eq([])

      second = described_class.visible(section, through: 2)
      expect(second["revealed_stages"].map { |stage| stage["number"] }).to eq([ 2 ])
      expect(second.to_json).not_to include(case_file["answer_key"]["stages"].last["evidence"], case_file["answer_key"]["causes"].first)

      expect(described_class.visible(section, through: 3)["revealed_stages"].size).to eq(2)
    end

    it "opens the stage after the frozen ones, and never past the last" do
      expect(stages.open_stage(section, 0)).to eq(1)
      expect(stages.open_stage(section, 2)).to eq(3)
      expect(stages.open_stage(section, 5)).to eq(3)
      expect(stages.open_stage(nil, 0)).to eq(1)
    end

    it "reads a stored stage without a prompt as unreadable, so it is never revealed" do
      malformed = section.merge("answer_key" => { "stages" => [ { "evidence" => "SENTINEL" } ] })

      expect(stages.count(malformed)).to eq(1)
      expect(described_class.visible(malformed, through: 2).to_json).not_to include("SENTINEL")
    end

    it "gives a prompt the symptom and the revealed stages through SectionContext, and nothing hidden" do
      context = SectionContext.render(described_class.visible(section, through: 2))

      expect(context).to include(case_file["symptom"], "Stage 2 evidence:", case_file["answer_key"]["stages"].first["prompt"])
      expect(context).not_to include(case_file["answer_key"]["stages"].last["evidence"], "causal", case_file["answer_key"]["causes"].first)
      expect(SectionContext.render(section)).not_to include("Stage 2")
    end
  end

  describe "answers across stages" do
    let(:section) { delivered }
    let(:frozen) { [ { "answer" => "A retry or a double click.", "frozen_at" => "2026-12-11T10:00:00Z" } ] }
    let(:with_stages) { described_class.with_frozen_stages(section, frozen) }

    it "counts a section with a frozen stage as answered while the open stage is blank" do
      expect(described_class.answered?("", section)).to be(false)
      expect(described_class.answered?("", with_stages)).to be(true)
      expect(described_class.answered?("   ", described_class.with_frozen_stages(section, [ frozen.first.merge("answer" => " ") ]))).to be(false)
    end

    it "gives the answer as each stage's answer in order" do
      expect(described_class.answer_for("The retry has no key.", with_stages))
        .to eq("Stage 1: A retry or a double click.\n\nStage 2: The retry has no key.")
      expect(described_class.answer_for("", section)).to be_nil
    end

    it "leaves the section data alone when nothing is frozen" do
      expect(described_class.with_frozen_stages(section, [])).to equal(section)
    end
  end

  describe "the judge" do
    let(:section) { delivered }
    let(:prompt) { SectionJudgePrompt.generate(kind: described_class, section: section, rung: "mid_level", locked: false) }

    it "judges with its own variant, which sees the private key and never the server stamps" do
      expect(described_class.judge_variant(section)).to eq(described_class::Judgment)
      expect(prompt[:prompt]).to include(case_file["answer_key"]["causes"].first, case_file["answer_key"]["stages"].last["evidence"])
      expect(prompt[:prompt]).not_to include("pitched_at", "mid_level\"")
      expect(prompt[:system]).to include("Pitched at: mid_level", *described_class::Judgment::DEFECTS.keys)
      expect(prompt[:response_schema]).to eq(described_class::Judgment.schema)
    end

    it "never falls back to an unjudged case" do
      expect(described_class.ships_unjudged?(section)).to be(false)
    end

    it "keeps a case on a keep verdict" do
      verdict = JudgeVerdict.parse({ "status" => "keep", "reason" => "The log narrows it." }, kind: described_class, section: section)

      expect(verdict.status).to eq(:keep)
      expect(described_class::Judgment.matches_key?(section, verdict)).to be(true)
    end

    described_class::Judgment::DEFECTS.each do |defect, principle|
      it "rejects #{defect} under #{principle}, so a retry names a known cause" do
        raw = { "status" => "reject", "defect" => defect, "evidence" => "the symptom", "reason" => "It shows the defect." }
        verdict = JudgeVerdict.parse(raw, kind: described_class, section: section)

        expect(verdict).to be_reject
        expect(verdict.principle).to eq(principle)
        expect(GenerationPrompt::RetryReasons.line(verdict.principle)).to be_present
      end
    end

    [
      { "status" => "edit", "reason" => "x" },
      { "status" => "keep" },
      { "status" => "keep", "reason" => "x", "extra" => 1 },
      { "status" => "keep", "reason" => "x" * 601 },
      { "status" => "reject", "defect" => "too_hard", "evidence" => "e", "reason" => "r" },
      { "status" => "reject", "defect" => "unsolvable", "reason" => "r" },
      "keep"
    ].each do |raw|
      it "refuses the reply #{raw.inspect.truncate(60)}" do
        expect { JudgeVerdict.parse(raw, kind: described_class, section: section) }.to raise_error(JudgeVerdict::Invalid)
      end
    end

    it "accepts no edit, so the public case never changes after judging" do
      expect(described_class::Judgment.valid_edit?({ "scenario" => "x" })).to be(false)
    end
  end

  describe "findings" do
    let(:plan) do
      DailyPlan::Result.new(daily_kinds: [], rotation: nil, reinforcement: [], due_checks: [], established: [], **DailyPlan::NO_FOURTH_TRACK,
        code_review_gotcha: nil, featured_concept: nil, scenario_flavor: nil, shared_concept: nil, waiting_checks: [], size: nil,
        code_review_mode: nil, code_review_source: nil, code_review_files: nil, selected_kinds: [ described_class ])
    end

    it "hosts finding practice without reading the support mode, which a target later makes Independent" do
      [ {}, { "debugging" => "guided" }, { "debugging" => "independent" } ].each do |modes|
        expect(described_class.finding_host?(plan.with(support_modes: modes), files: 1..1)).to be(true)
      end
    end

    it "is a finding artifact in either mode once it holds its symptom" do
      expect(described_class.finding_artifact?(delivered(mode: "independent"))).to be(true)
      expect(described_class.finding_artifact?(delivered(FakeService::Debugging::GUIDED, mode: "guided"))).to be(true)
      expect(described_class.finding_artifact?(case_file.except("symptom"))).to be(false)
    end

    it "counts only an Independent section as a finding source" do
      expect(described_class.mastery_evidence?(delivered(FakeService::Debugging::GUIDED, mode: "guided"))).to be(false)
      expect(described_class.mastery_evidence?(delivered(mode: "independent"))).to be(true)
    end

    it "offers no immediate finding attempt, which every other kind with findings offers" do
      expect(described_class.immediate_finding?).to be(false)
      expect(ExerciseSection.all.excluding(described_class).map(&:immediate_finding?)).to all(be(true))
    end

    it "tells the finding judge its first stage is meant to leave the cause open, and no other kind adds a note" do
      expect(described_class.finding_judge_note).to include("underdetermined")
      expect(described_class.finding_judge_note).to include("reject for a tie only when nothing in the symptom favours one")
      expect(ExerciseSection.all.excluding(described_class).map(&:finding_judge_note)).to all(be_nil)
    end
  end

  describe "grading" do
    let(:section) { delivered }
    let(:frozen) do
      [ { "answer" => "A retry or a double click; check the job log.", "frozen_at" => "2026-12-11T10:00:00Z" },
        { "answer" => "One enqueue, so the retry charged again.", "frozen_at" => "2026-12-11T10:05:00Z" } ]
    end

    it "lists each stage with the evidence visible when it was answered and its frozen answer" do
      context = described_class.review_context(section: described_class.with_frozen_stages(section, frozen), answer: nil, rating: "right_level")

      expect(context).to include("Stage 1\nEvidence visible when answered: the symptom", frozen.first["answer"],
                                 "Stage 2\nEvidence visible when answered: the symptom, the evidence of every stage before it, and: " \
                                 "#{case_file["answer_key"]["stages"].first["evidence"]}",
                                 frozen.second["answer"], "Their self-rating: right_level")
      expect(context).to include("Private key (hidden from the engineer; known here only for grading)", case_file["answer_key"]["causes"].first)
    end

    it "marks a stage never reached as ungraded, and a stage reached but left blank as skipped" do
      unreached = described_class.review_context(section: described_class.with_frozen_stages(section, frozen.first(1)), answer: nil, rating: nil)
      expect(unreached).to include("Stage 2: never reached. Ungraded", "Stage 3: never reached. Ungraded")

      blank = frozen.first(1) + [ { "answer" => "", "frozen_at" => "2026-12-11T10:05:00Z" } ]
      reached = described_class.review_context(section: described_class.with_frozen_stages(section, blank), answer: nil, rating: nil)
      expect(reached).to include("Stage 2\nEvidence visible when answered", "Frozen answer: (skipped)", "Stage 3: never reached")
    end

    it "grades what each stage could see, credits qualified diagnoses and never rewards a guessed cause" do
      note = described_class.grading_note(section: section, answer: "")

      expect(note).to include("only on the evidence visible when it was answered", "discriminating observation",
                              "qualified diagnosis", "Never reward a guessed cause", "never reached is ungraded")
      expect(described_class.improved_code?).to be(false)
    end

    it "pitches each rung with its own expectation" do
      expect(described_class.difficulty_definition(rung: "junior").to_s).to include("what to check first")
      expect(described_class.difficulty_definition(rung: "principal_engineer").to_s).to include("blast radius")
    end
  end

  describe "the generation prompt" do
    let(:user) { User.new(email: "debugging-snapshot@example.com", skill_level: "mid_level", focus_areas: []) }

    def render_debugging(support_modes: {})
      plan = plan_for(daily_kinds: DailyKinds::DEFAULT, support_modes: support_modes)
      rungs = KindDifficulty.none.rungs(skill_level: "mid_level").merge("debugging" => "mid_level")
      GenerationPrompt.new(user, "ruby_rails", plan: plan, history: [], delivered_history: [], difficulty: KindDifficulty.none,
                           ladders: {}, retention_annotation: generation_retention_annotation, kind_rungs: rungs)
                      .render(only: described_class)
    end

    it "renders the debugging section exactly as recorded" do
      expect_prompt_snapshot("generation_user__debugging__independent", render_debugging)
    end

    it "asks for the stage and key counts the boundary holds" do
      guidance = described_class.generation_guidance(vocabulary: [ "x" ])

      expect(guidance).to include("in 2-3 stages", "(1-2 of them)", "in 2-5 steps", "lists 1-3 causes")
    end

    it "drafts a case through the fake provider, keeps it at the boundary and keeps it at the judge" do
      prompt = render_debugging
      drafted = JSON.parse(FakeService::REPLIES.fetch("generate_exercise").call(prompt)).fetch("debugging")
      kept = delivered(drafted)
      judged = SectionJudgePrompt.generate(kind: described_class, section: kept, rung: "mid_level", locked: false)
      verdict = JudgeVerdict.parse(JSON.parse(FakeService::REPLIES.fetch("judge_section").call(judged[:prompt])),
                                   kind: described_class, section: kept)

      expect(kept["answer_key"]["stages"].size).to eq(2)
      expect(verdict.status).to eq(:keep)
    end

    it "returns the mid-level case in a fake draft that does not ask for one, as the fake returns every offered kind" do
      expect(JSON.parse(FakeService::REPLIES.fetch("generate_exercise").call("no schema here")).fetch("debugging"))
        .to eq(FakeService::Debugging::DUPLICATE_CHARGE)
    end

    it "renders the Guided debugging section exactly as recorded" do
      expect_prompt_snapshot("generation_user__debugging__guided", render_debugging(support_modes: { "debugging" => "guided" }))
    end

    it "asks for hints only in a Guided case" do
      guided = [ described_class.generation_guidance(vocabulary: [ "x" ], support_mode: "guided"),
                 described_class.schema_fragment(label: "x", support_mode: "guided") ]
      independent = [ described_class.generation_guidance(vocabulary: [ "x" ], support_mode: "independent"),
                      described_class.schema_fragment(label: "x", support_mode: "independent") ]

      expect(guided.join).to include(%("hint"), "never names the cause", "at most #{described_class::Guided::MAX_HINT_LENGTH} characters")
      expect(independent.join).not_to include(%("hint"))
      expect(independent).to eq([ described_class.generation_guidance(vocabulary: [ "x" ]), described_class.schema_fragment(label: "x") ])
    end

    it "drafts the Guided case through the fake provider when the prompt asks for hints, and the boundary and judge keep it" do
      prompt = render_debugging(support_modes: { "debugging" => "guided" })
      drafted = JSON.parse(FakeService::REPLIES.fetch("generate_exercise").call(prompt)).fetch("debugging")
      kept = delivered(drafted, mode: "guided")
      judged = SectionJudgePrompt.generate(kind: described_class, section: kept, rung: "mid_level", locked: false)

      expect(drafted).to eq(FakeService::Debugging::GUIDED)
      expect(kept["hint"]).to eq(drafted["hint"])
      expect(JSON.parse(FakeService::REPLIES.fetch("judge_section").call(judged[:prompt]))["status"]).to eq("keep")
    end

    { "senior" => [ "CACHE_STAMPEDE", "cache_stampede" ], "principal_engineer" => [ "MIGRATION_LOCK", "lock_contention" ] }
      .each do |level, (name, concept)|
        it "drafts the #{level} case for a #{level} prompt, and the boundary keeps it" do
          drafted = FakeService::Debugging.section("- Skill level: #{level} (junior)\n\"debugging\": {")
          kept = delivered(drafted)

          expect(drafted).to equal(FakeService::Debugging.const_get(name))
          expect(kept["concept"]).to eq(concept)
          expect(ConceptVocabulary::DEBUGGING_CONCEPTS).to include(concept)
          expect(stages.count(kept)).to be_between(2, 3)
        end
      end
  end

  describe "the Guided format" do
    let(:guided_case) { FakeService::Debugging::GUIDED.deep_dup }
    let(:section) { delivered(guided_case, mode: "guided") }
    let(:guided) { described_class::Guided }
    let(:hints) { guided_case["answer_key"]["stages"].map { |stage| stage["hint"] } }

    it "uses the same case as Independent, with one hint per stage" do
      expect(guided_case.except("hint").merge("answer_key" => guided_case["answer_key"].merge(
        "stages" => guided_case["answer_key"]["stages"].map { |stage| stage.except("hint") }
      ))).to eq(case_file)
    end

    it "keeps stage 1's hint public and each later hint under answer_key with its stage" do
      expect(section["hint"]).to eq(guided_case["hint"])
      expect(section["support_mode"]).to eq("guided")
      expect(section["answer_key"]["stages"].map { |stage| stage["hint"] }).to eq(hints)
    end

    it "refuses a Guided case missing a hint, or with one past #{described_class::Guided::MAX_HINT_LENGTH} characters, as stages_unusable" do
      too_long = "x" * (guided::MAX_HINT_LENGTH + 1)
      [ ->(s) { s.delete("hint") }, ->(s) { s["hint"] = " " }, ->(s) { s["hint"] = too_long },
        ->(s) { s["answer_key"]["stages"][1].delete("hint") }, ->(s) { s["answer_key"]["stages"][0]["hint"] = too_long } ].each do |change|
        expect(refusal(guided_case.deep_dup.tap { |s| change.call(s) }, mode: "guided")).to eq("debugging.stages_unusable")
      end
      expect(refusal(guided_case.merge("hint" => "x" * guided::MAX_HINT_LENGTH), mode: "guided")).to be_nil
    end

    it "strips every hint from an Independent case, whatever the provider wrote" do
      independent = delivered(guided_case, mode: "independent")

      expect(independent).not_to have_key("hint")
      expect(independent["answer_key"]["stages"].flat_map(&:keys).uniq).to eq(%w[evidence prompt])
      expect(delivered(guided_case)).not_to have_key("hint")
    end

    it "reveals each later hint only with its stage" do
      first = described_class.visible(section, through: 1)
      second = described_class.visible(section, through: 2)

      expect(first["hint"]).to eq(guided_case["hint"])
      expect(first.to_json).not_to include(*hints)
      expect(second["revealed_stages"].map { |stage| stage["hint"] }).to eq([ hints.first ])
      expect(second.to_json).not_to include(hints.last)
      expect(stages.hint(second, 1)).to eq(guided_case["hint"])
      expect(stages.hint(second, 2)).to eq(hints.first)
      expect(stages.hint(second, 3)).to be_nil
    end

    it "leaves an Independent stage's projection without a hint key" do
      expect(described_class.visible(delivered, through: 3)["revealed_stages"].flat_map(&:keys).uniq).to eq(%w[number prompt evidence])
    end

    it "gives the duck the hints already shown, and no later one" do
      context = SectionContext.render(described_class.visible(section, through: 2))

      expect(context).to include("Stage 1 hint: #{guided_case["hint"]}", "Stage 2 hint: #{hints.first}")
      expect(context).not_to include(hints.last)
    end

    describe "the stage sub-prompts" do
      def frozen(count) = Array.new(count) { |i| { "answer" => "Answer #{i + 1}", "frozen_at" => "2026-12-11T10:00:00Z" } }
      def labels(role) = I18n.t("sections.debugging.guided.sub_prompts.#{role}")

      it "scaffolds the open stage with the questions for its role" do
        expect(described_class.scaffold_labels(section)).to eq(labels(:first))
        expect(described_class.scaffold_labels(described_class.with_frozen_stages(section, frozen(1)))).to eq(labels(:middle))
        expect(described_class.scaffold_labels(described_class.with_frozen_stages(section, frozen(2)))).to eq(labels(:last))
        expect(described_class.scaffold_template(section)).to eq("#{labels(:first).join("\n\n\n")}\n")
      end

      it "gives a two-stage case's second stage the last stage's questions" do
        two_stage = FakeService::Debugging::TIME_ZONE_TEST.merge("support_mode" => "guided")

        expect(described_class::Guided.labels(two_stage, 2)).to eq(labels(:last))
      end

      it "asks fixed questions that match the stage roles in the plan" do
        expect(labels(:first)).to eq([ "Likely causes:", "What to check first, and why:" ])
        expect(labels(:middle)).to eq([ "What the new evidence rules in or out:", "What's left:" ])
        expect(labels(:last)).to eq([ "The cause, or the likely cause and what would confirm it:", "The fix:", "How to verify it:" ])
      end

      it "scaffolds nothing in an Independent case, and the kind sets no default scaffold" do
        expect(described_class.scaffold_labels(delivered)).to eq([])
        expect(described_class.scaffold_template(delivered)).to be_nil
        expect(described_class.scaffolded?).to be(false)
      end

      it "counts an untouched scaffold at any stage as unanswered, and stores it blank" do
        exercise = DailyExercise.new(problem_set: { "debugging" => section })
        [ 0, 1, 2 ].each do |count|
          template = described_class.scaffold_template(described_class.with_frozen_stages(section, frozen(count)))

          expect(described_class.answered?(template, section)).to be(false)
          expect(DailyResponse.normalize_answers({ "debugging" => template }, exercise)).to eq("debugging" => "")
        end
      end

      it "gives each stage's answer as stored, keeping the questions it answers" do
        written = "Likely causes:\nA retry.\nWhat to check first, and why:\nThe gateway log."
        with_one = described_class.with_frozen_stages(section, [ { "answer" => written, "frozen_at" => "2026-12-11T10:00:00Z" } ])
        open = "What the new evidence rules in or out:\nThe log rules out a double click.\n\nWhat's left:\n"

        expect(described_class.answered?(written, section)).to be(true)
        expect(described_class.answer_for(open, with_one))
          .to eq("Stage 1: #{written}\n\nStage 2: What the new evidence rules in or out:\nThe log rules out a double click.\n\nWhat's left:")
        expect(described_class.answer_in_words(open, with_one)).to eq(described_class.answer_for(open, with_one))
      end

      it "leaves out a stage that holds only its questions" do
        untouched = described_class.scaffold_template(section)
        with_one = described_class.with_frozen_stages(section, [ { "answer" => untouched, "frozen_at" => "2026-12-11T10:00:00Z" } ])

        expect(described_class.answer_for("What's left:\nThe gateway.", with_one)).to eq("Stage 2: What's left:\nThe gateway.")
      end

      it "counts a frozen stage that kept only its labels as unanswered" do
        untouched = described_class.scaffold_template(section)
        with_one = described_class.with_frozen_stages(section, [ { "answer" => untouched, "frozen_at" => "2026-12-11T10:00:00Z" } ])

        expect(described_class.answered?("", with_one)).to be(false)
      end
    end

    it "tells the grader which support the engineer had" do
      expect(described_class.review_context(section: section, answer: nil, rating: nil)).to include("\nSupport: Guided\n")
      expect(described_class.review_context(section: delivered, answer: nil, rating: nil)).to include("\nSupport: Independent\n")
    end

    it "pitches the Guided judge at the hints, and leaves the Independent judge unchanged" do
      guided_system = SectionJudgePrompt.generate(kind: described_class, section: section, rung: "junior", locked: false)
      independent = SectionJudgePrompt.generate(kind: described_class, section: delivered, rung: "junior", locked: false)

      expect(guided_system[:system]).to include(DebuggingPrompt::GUIDED_LINE)
      expect(guided_system[:prompt]).to include(guided_case["hint"], hints.last)
      expect(independent[:system]).not_to include(DebuggingPrompt::GUIDED_LINE)
    end
  end
end
