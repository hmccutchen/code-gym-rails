require "rails_helper"

RSpec.describe SectionJudgePrompt do
  cases = {
    "code_review_application" => [ ExerciseSection::CodeReview,
      { "question" => "Explain the consequence and a fix.", "snippet" => "orders.each { |order| order.customer.name }",
        "concept" => "n_plus_one", "answer_key" => { "issue" => "SENTINEL-KEY" }, "pitched_at" => "mid_level" }, "mid_level", false ],
    "code_review_locked" => [ ExerciseSection::CodeReview,
      { "question" => "What is wrong?", "snippet" => "Order.all.each { |o| o.user.name }", "concept" => "n_plus_one",
        "teaching_note" => "hint", "pitched_at" => "senior", "eased" => true, "source" => "SENTINEL-SOURCE" }, "senior", true ],
    "design_comparison" => [ ExerciseSection::DesignComparison,
      { "title" => "Rates", "scenario" => "A rates file.", "question" => "Which would you ship?", "piece_a" => "a", "piece_b" => "b",
        "concept" => "information_hiding", "answer_key" => "SENTINEL-KEY", "pitched_at" => "junior" }, "junior", false ],
    "code_review_bug_hunt" => [ ExerciseSection::CodeReview,
      { "question" => "What's wrong, why, and how would you fix it?", "purpose" => "Remove every even number from nums.",
        "snippet" => "def remove_evens(nums)\n  nums.each { |n| nums.delete(n) if n.even? }\n  nums\nend",
        "concept" => "array_mutation_pitfalls", "teaching_note" => "hint", "answer_key" => "SENTINEL-KEY",
        "pitched_at" => "principal_engineer" }, "principal_engineer", false ],
    "pattern" => [ ExerciseSection::Pattern,
      { "title" => "Memoize", "why" => "Repeat work", "scenario" => "s", "question" => "When would you cache this?",
        "concept" => "memoization", "teaching_note" => "hint" }, "mid_level", false ]
  }.freeze

  {
    test_file: "expect(repository).to receive(:fetch).and_return(record)",
    schema_review: "CREATE TABLE entries (owner_id integer)"
  }.each do |mode, snippet|
    it "names captured #{mode} only in opted-in demand context" do
      section = { "snippet" => snippet, "question" => "Review the stated constraint.", "concept" => "indexes" }
      request = described_class.generate(kind: ExerciseSection::CodeReview, section: section, rung: "senior", locked: false,
        assess_demand: true, demand_mode: mode)
      expect(request[:prompt]).to include("Captured review mode: #{mode}")
      expect(request[:response_schema].to_json).to include("demand")
    end
  end

  describe "ordinary Coding Challenge checks" do
    {
      "contradictory_prices" => [ "reasoning_failure if contradictory requirements make the task impossible" ],
      "rounding_boundary" => [ "underdetermined only when a missing rule changes which observable outcomes are defensible", "Never invent that rule" ],
      "concurrent_reservations" => [ "Trace a possible implementation", "including side effects", "constraints that interact in the same case" ],
      "equivalent_implementations" => [ "Allow equivalent implementations", "details that do not affect correctness need no extra specification" ],
      "padded_task" => [ "incidental complexity add no demand", "level mismatch alone is not grounds for rejection" ]
    }.each do |name, checks|
      it "supplies the checks for #{name} without exposing an expected answer" do
        fixture = JSON.parse(Rails.root.join("spec/fixtures/judge/challenge_#{name}.json").read)
        section = fixture.fetch("section").merge("answer_key" => { "solution" => "PRIVATE SOLUTION" })
        request = described_class.generate(kind: ExerciseSection.for(fixture.fetch("kind")), section: section,
          rung: fixture.fetch("rung"), locked: fixture.fetch("locked"), assess_demand: true, demand_mode: :challenge)
        instructions, artifact = request.fetch(:prompt).split("The section as delivered:", 2)

        expect(instructions).to include(*checks)
        expect(instructions).to include("Pitched at: #{fixture.fetch("rung")}")
        expect(JSON.parse(artifact)).to eq(fixture.fetch("section"))
        expect(request.values.to_json).not_to include("PRIVATE SOLUTION")
        expect(request.fetch(:response_schema).to_json).to include("demand")
      end
    end
  end

  it "renders demand validation bounds from their shared authority" do
    stub_const("DemandJudgment::MIN_TEXT_LENGTH", 10)
    stub_const("DemandJudgment::MAX_QUOTE_LENGTH", 200)
    stub_const("DemandJudgment::MAX_REASON_LENGTH", 500)
    kind, section, rung, locked = cases.fetch("code_review_application")
    request = described_class.generate(kind: kind, section: section, rung: rung, locked: locked, assess_demand: true)
    expect(request[:prompt]).to include("10 to 200 characters", "reason of 10 to 500 characters")
  end

  # One case per branch: a locked discovery kind with server stamps, a kind with judge guidance and an answer key, a non-discovery kind.
  cases.each do |name, (kind, section, rung, locked)|
    it "renders the #{name} verdict request exactly as recorded, with no answer key or server stamp" do
      request = described_class.generate(kind: kind, section: section, rung: rung, locked: locked, assess_demand: name == "code_review_application")

      expect(request.keys).to eq(%i[response_schema system prompt])
      expect_prompt_snapshot("judge__#{name}__system", request[:system])
      expect_prompt_snapshot("judge__#{name}__prompt", request[:prompt])
      expect_prompt_snapshot("judge__#{name}__schema", JSON.pretty_generate(request[:response_schema]))
      expect(request.values.to_json).not_to include("SENTINEL")
    end
  end

  it "shows a multi-file code review's files with the changed line numbers the page marks, and none of the provider's quotes" do
    quotes = ExerciseSection::CodeReview::CHANGED_PART
    section = FakeService::MULTI_FILE_CODE_REVIEW.deep_dup
    section["file_1_#{quotes}"] = [ "def lifetime_total_cents", "SENTINEL-UNMARKED-QUOTE" ]
    ExerciseSection::CodeReview.reject_unusable!(section, language: "ruby_rails", file_range: 2..2)

    request = described_class.generate(kind: ExerciseSection::CodeReview, section: section, rung: "senior", locked: false)

    expect_prompt_snapshot("judge__code_review_multi_file__prompt", request[:prompt])
    expect(request[:prompt]).to include("Changed lines: 4\n1 | class Customer < ApplicationRecord", "4 |   def lifetime_total_cents")
    expect(request[:prompt]).not_to match(/"file_\d_/)
    expect(request.values.to_json).not_to include("SENTINEL")
  end

  KindDifficulty::LEVELS.each do |rung|
    it "renders the PR Review verdict request at #{rung} exactly as recorded" do
      section = FakeService::PrReview.section("flawed")
      ExerciseSection::CodeReview.reject_unusable!(section, language: "ruby_rails", file_range: 2..2, mode: :pr_review, variant_target: "flawed")
      section.merge!("review_variant" => "pr_review", "pitched_at" => rung)

      request = described_class.generate(kind: ExerciseSection::CodeReview, section: section, rung: rung, locked: false)

      expect_prompt_snapshot("judge__code_review_pr_review_#{rung}__system", request[:system])
      expect_prompt_snapshot("judge__code_review_pr_review__prompt", request[:prompt])
      expect_prompt_snapshot("judge__code_review_pr_review__schema", JSON.pretty_generate(request[:response_schema]))
    end
  end

  KindDifficulty::LEVELS.each do |rung|
    it "renders the Debugging verdict request at #{rung} exactly as recorded" do
      section = ProblemSetIngest.call({ "debugging" => FakeService::Debugging::DUPLICATE_CHARGE.deep_dup }, language: "ruby_rails",
        expected_keys: [ "debugging" ], daily: [ ExerciseSection::Debugging ], pitched_at: { "debugging" => rung }).problem_set.fetch("debugging")

      request = described_class.generate(kind: ExerciseSection::Debugging, section: section, rung: rung, locked: false)

      expect_prompt_snapshot("judge__debugging_#{rung}__system", request[:system])
      expect_prompt_snapshot("judge__debugging__prompt", request[:prompt])
      expect_prompt_snapshot("judge__debugging__schema", JSON.pretty_generate(request[:response_schema]))
    end
  end

  it "renders the Guided Debugging verdict request exactly as recorded" do
    section = ProblemSetIngest.call({ "debugging" => FakeService::Debugging::GUIDED.deep_dup }, language: "ruby_rails",
      expected_keys: [ "debugging" ], daily: [ ExerciseSection::Debugging ], pitched_at: { "debugging" => "junior" },
      support_modes: { "debugging" => "guided" }).problem_set.fetch("debugging")

    request = described_class.generate(kind: ExerciseSection::Debugging, section: section, rung: "junior", locked: false)

    expect_prompt_snapshot("judge__debugging_guided_junior__system", request[:system])
    expect_prompt_snapshot("judge__debugging_guided__prompt", request[:prompt])
    expect(JSON.pretty_generate(request[:response_schema])).to eq(File.read(PromptSnapshotHelpers::PROMPT_SNAPSHOT_DIR.join("judge__debugging__schema.txt")))
  end

  it "leaves out of the Debugging case's first view the concept the page hides before submission, and every answer-key field" do
    section = FakeService::Debugging::DUPLICATE_CHARGE.deep_dup
    prompt = described_class.generate(kind: ExerciseSection::Debugging, section: section, rung: "mid_level", locked: false)[:prompt]
    sees_first = JSON.parse(prompt.split("Hidden until each stage is reached").first.delete_prefix("What the engineer sees first:"))

    expect(ExerciseSection::Debugging.concept_shown_before_submission?(section)).to be(false)
    expect(sees_first.keys).not_to include("concept", *ExerciseSection.all_answer_key_fields)
  end

  it "describes each Debugging defect the parser accepts, and no other" do
    expect(DebuggingPrompt::DEFECT_GUIDANCE.keys).to match_array(ExerciseSection::Debugging::Judgment::DEFECTS.keys)
  end

  it "never shows the judge a planted key, for any kind that plants one" do
    ExerciseSection.all.select(&:planted_key?).each do |kind|
      section = FakeService::EXERCISE_PROBLEM_SET.fetch(kind.key).deep_dup
      section["answer_key"] = section.fetch("answer_key").deep_transform_values { |_| "SENTINEL-PLANTED" }

      request = described_class.generate(kind: kind, section: section, rung: "junior", locked: false)

      expect(request.values.to_json).not_to include("SENTINEL"), "#{kind.key} leaked its key"
    end
  end

  it "shares its visible step, which drops answer keys, server stamps and the kind's hidden fields" do
    kind = ExerciseSection::CodeReview
    section = FakeService::EXERCISE_PROBLEM_SET.fetch(kind.key).merge("pitched_at" => "senior", "file_1_changed" => [ "x" ])

    expect(described_class.visible(kind, section).keys)
      .to match_array(section.keys - [ "answer_key", "pitched_at", "file_1_changed" ])
  end

  it "shares the kind definition with review and walkthroughs, including bounded principal bug hunts", :aggregate_failures do
    ExerciseSection.offered.product(KindDifficulty::LEVELS).each do |kind, rung|
      sections = [ FakeService::EXERCISE_PROBLEM_SET.fetch(kind.key) ]
      sections << cases.fetch("code_review_bug_hunt")[1] if kind == ExerciseSection::CodeReview
      sections.each do |section|
        definition = kind.difficulty_definition(rung: rung, section: section)
        request = described_class.generate(kind: kind, section: section, rung: rung, locked: false)
        graded = ReviewPrompt.section_prompt(key: kind.key, section: section, answer: "A synthetic answer.", rung: rung)
        walked = ReviewPrompt.walkthrough_prompt(key: kind.key, section: section, rung: rung)

        expect(request.values_at(:system, :prompt).join("\n")).to include("Level meaning: #{definition}")
        expect([ graded, walked ]).to all(include(definition.to_s))
        next if kind.judge_variant(section)

        expect(request).to eq(described_class.generate(kind: kind, section: section.except(*ExerciseSection.all_answer_key_fields),
                                                       rung: rung, locked: false))
      end
    end
  end

  it "sees one section and nothing about the day, the engineer or their history" do
    expect(described_class.method(:generate).parameters)
      .to eq([ [ :keyreq, :kind ], [ :keyreq, :section ], [ :keyreq, :rung ], [ :keyreq, :locked ], [ :key, :assess_demand ], [ :key, :demand_mode ] ])
  end

  it "asks for the checks to be worked through internally and the reply to be only the JSON verdict" do
    expect(described_class::SYSTEM)
      .to include("Work through these checks internally")
      .and include("Reply with only the JSON verdict, with no text before or after it.")
  end

  it "enumerates the rejection principles and issue types from JudgeVerdict's own constants" do
    expect(described_class::PRINCIPLE_GUIDANCE.keys).to eq(JudgeVerdict::PRINCIPLES)
    expect(described_class::SYSTEM).to include("Rejection principles, the only #{JudgeVerdict::PRINCIPLES.size}:")
    JudgeVerdict::PRINCIPLES.each do |principle|
      expect(described_class::SYSTEM).to include("- #{principle}: #{described_class::PRINCIPLE_GUIDANCE.fetch(principle)}")
    end
    expect(described_class::SYSTEM)
      .to include("Issues, the only #{JudgeVerdict::ISSUE_TYPES.size}: #{JudgeVerdict::ISSUE_TYPES.join(', ')}.")
  end
  describe ".for_finding" do
    finding_cases = {
      "code_review" => [ ExerciseSection::CodeReview, { "question" => "What changes as more rows arrive?", "snippet" => "rows.map { |row| row.account.name }",
        "concept" => "n_plus_one", "teaching_note" => "hint", "answer_key" => "SENTINEL-KEY" }, "customers.each(&:location)", false ],
      "system_design" => [ ExerciseSection::SystemDesign, { "question" => "Design the alert path.", "support_mode" => "independent",
        "functional_requirements" => [ "Page once per incident." ], "constraints" => [ "The gateway resends a reading." ],
        "concept" => "failure_recovery", "answer_key" => { "reference_design" => "SENTINEL-KEY" } }, "The courier repeats events.", false ],
      "challenge_immediate" => [ ExerciseSection::Challenge, { "question" => "Sort a copy without changing the original array.",
        "starter_code" => "def sorted(values)\nend", "concept" => "array_mutation_pitfalls", "teaching_note" => "SENTINEL-HINT" },
        "Sort the numbers. Do not modify the input array.", true ],
      "debugging" => [ ExerciseSection::Debugging, FakeService::Debugging::DUPLICATE_CHARGE.merge("support_mode" => "independent",
        "answer_key" => { "causes" => [ "SENTINEL-KEY" ] }), "Order 12 shows two refunds for one return.", false ]
    }.freeze

    finding_cases.each do |name, (kind, section, prior, immediate)|
      it "renders the #{name} finding judgment exactly as recorded, with no answer key" do
        request = described_class.for_finding(kind, section, rung: "mid_level", locked: false, prior_artifact: prior, immediate: immediate)

        expect_prompt_snapshot("judge_finding__#{name}__system", request[:system])
        expect_prompt_snapshot("judge_finding__#{name}__prompt", request[:prompt])
        expect(request.values.to_json).not_to include("SENTINEL")
      end
    end
  end
end
