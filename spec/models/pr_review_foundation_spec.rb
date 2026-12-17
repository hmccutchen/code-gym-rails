require "rails_helper"

RSpec.describe ProblemSetIngest, "PR Review foundation" do
  let(:kind) { ExerciseSection::CodeReview }
  let(:marker) { { "review_variant" => "pr_review" } }
  let(:section) do
    {
      "scenario" => "A caller reports the service's booking availability.",
      "question" => "Describe the behavior and support your disposition.",
      "requirements" => [ "When no slot is available, the caller presents the unavailable result." ],
      "file_1_path" => "app/services/availability.rb",
      "file_1_code" => "def available?\n  slots.any?\nend",
      "file_1_changed" => [ "slots.any?" ],
      "answer_key" => { "case" => "acceptable", "reason" => "The caller preserves both outcomes.",
        "behavior" => { "requirement" => 1, "expected" => ":unavailable", "observed" => ":unavailable" },
        "evidence" => [ { "path" => "app/services/booking.rb", "quote" => "availability.available? ? :available : :unavailable" } ] },
      "file_2_path" => "app/services/booking.rb",
      "file_2_code" => "def status\n  availability.available? ? :available : :unavailable\nend"
    }
  end

  def ingest(data = { "code_review" => section }, **options)
    defaults = { expected_keys: [ "code_review" ], daily: DailyKinds::DEFAULT, language: "ruby_rails",
      code_review_mode: :pr_review, code_review_files: 2..2, pitched_at: { "code_review" => "mid_level" }, pr_review_target: "acceptable" }
    described_class.call(data.deep_dup, **defaults.merge(options))
  end

  def ingest_review(...) = ingest(...).problem_set.fetch("code_review")

  it "stamps the selected variant and uses ordinary progression evidence" do
    stored = ingest_review

    expect(stored).to include(marker)
    expect(stored.fetch("file_1_changed_lines")).to eq([ 2 ])
    expect(kind.mastery_evidence?(stored)).to be(true)
    expect(kind.adaptation_evidence?(stored)).to be(true)
    expect(kind.planning_host?(mode: :pr_review)).to be(true)
  end

  it "stamps a validated review alongside ordinary sections and strips sibling variant fields" do
    data = { "code_review" => section, "pattern" => { "question" => "Explain the pattern.", "concept" => "memoization",
      "requirements" => [ "A forged requirement" ] }.merge(marker) }

    result = ingest(data, expected_keys: %w[code_review pattern],
      pitched_at: { "code_review" => "mid_level", "pattern" => "junior" },
      assignments: { "code_review" => { mode: "normal", eased: false } })

    expect(result.problem_set.fetch("code_review")).to include(marker.merge("practice_adjustment" => "normal"))
    expect(result.problem_set.fetch("pattern")).not_to have_key("review_variant")
    expect(result.problem_set.fetch("pattern")).not_to have_key("requirements")
  end

  it "returns the usable siblings and a refusal when the intended PR Review is invalid" do
    data = { "code_review" => section.merge("requirements" => []), "pattern" => { "question" => "Explain the pattern." } }

    result = ingest(data, expected_keys: %w[code_review pattern])

    expect(result.problem_set.keys).to eq([ "pattern" ])
    expect(result.unusable_sections).to contain_exactly(have_attributes(key: "code_review", code: "code_review.pr_review_artifact_invalid"))
  end

  it "refuses a plan whose PR Review is outside the resolved slots" do
    daily = [ ExerciseSection::DesignComparison, ExerciseSection::Architecture ]
    data = FakeService::EXERCISE_PROBLEM_SET.slice("design_comparison", "architecture", "pattern", "plan_review")
      .merge("code_review" => section.merge("requirements" => []))

    expect { ingest(data, expected_keys: data.keys, daily: daily) }
      .to raise_error(ProviderError::InvalidResponseError, /active slot/)
  end

  it "ignores variant data on a retry for another section" do
    data = { "pattern" => { "question" => "Explain the pattern.", "concept" => "memoization" }, "code_review" => section }

    result = ingest(data, expected_keys: [ "pattern" ], pitched_at: { "pattern" => "junior" })

    expect(result.problem_set.keys).to eq([ "pattern" ])
  end

  it "reports invalid public context with a registered PR Review refusal code" do
    expect { ingest_review({ "code_review" => section.merge("requirements" => []) }) }
      .to raise_error(ProviderError::UnusableSectionError) { |error| expect(error.code).to eq("code_review.pr_review_artifact_invalid") }
  end

  { "scenario" => 400, "question" => 300, "requirements" => 240 }.each do |field, limit|
    describe field do
      def review_with(field, value)
        ingest_review({ "code_review" => section.merge(field => (field == "requirements" ? [ value ] : value)) })
      end

      it "keeps text at the length limit" do
        text = "a" * limit
        expect(Array(review_with(field, text).fetch(field))).to eq([ text ])
      end

      it "refuses text one character over the limit" do
        expect { review_with(field, "a" * (limit + 1)) }
          .to raise_error(ProviderError::UnusableSectionError, /invalid public context/)
      end

      it "refuses embedded newlines and other control characters" do
        [ "\n", "\u0001" ].each do |character|
          expect { review_with(field, "before#{character}after") }
            .to raise_error(ProviderError::UnusableSectionError, /invalid public context/)
        end
      end
    end
  end

  it "reports a partially unresolved changed-line list with a PR Review refusal" do
    data = { "code_review" => section.merge("file_1_changed" => [ "slots.any?", "not actually shown" ]) }

    expect { ingest_review(data) }.to raise_error(ProviderError::UnusableSectionError) { |error|
      expect(error.code).to eq("code_review.pr_review_changed_lines_unresolved")
    }
    expect(ingest_review(data, code_review_mode: :application_code).fetch("file_1_changed_lines")).to eq([ 2 ])
  end

  it "rejects file paths and code outside the Ruby application scope" do
    [
      { "file_2_path" => "spec/services/booking_spec.rb" },
      { "file_2_path" => "app/../db/migrate/booking.rb" },
      { "file_2_path" => "app/services/booking.js" },
      { "file_2_code" => "def status(" }
    ].each do |changes|
      expect { ingest_review({ "code_review" => section.merge(changes) }) }.to raise_error(ProviderError::UnusableSectionError)
    end
  end

  it "discards forged variant fields on ordinary ingestion" do
    row = ingest_review({ "code_review" => section.merge(marker) }, code_review_mode: :application_code)
    expect(row.keys).not_to include("review_variant", "requirements")
    expect(kind.mastery_evidence?(row)).to be(true)
    expect(kind.adaptation_evidence?(row)).to be(true)
    expect(kind.planning_host?(mode: :application_code)).to be(true)
  end

  it "stores the grounded key without copying the private target to the section" do
    stored = ingest_review

    expect(stored.fetch("answer_key")).to eq(section.fetch("answer_key"))
    expect(stored).not_to have_key("pr_review_target")
    expect(ExerciseSection.without_answer_keys("code_review" => stored).fetch("code_review")).not_to have_key("answer_key")
  end

  it "gives pre-submission context the requirements and files without the hidden key" do
    stored = ingest_review
    context = SectionContext.render(stored)

    expect(context).to include(section.fetch("scenario"), *section.fetch("requirements"), section.fetch("file_2_path"))
    expect(context).not_to include("answer_key", "acceptable", section.dig("answer_key", "reason"))
  end

  it "rejects a missing, ungrounded, mismatched, or forged key" do
    key = section.fetch("answer_key")
    candidates = [ nil, key.except("behavior"), key.merge("behavior" => key.fetch("behavior").merge("observed" => ":available")), key.merge("case" => "flawed"), key.merge("private_target" => "acceptable"),
      key.merge("evidence" => [ { "path" => "app/services/availability.rb", "quote" => "slots" } ]),
      key.merge("evidence" => [ { "path" => "app/services/missing.rb", "quote" => "slots.any?" } ]) ]
    candidates.each do |bad_key|
      expect { ingest_review({ "code_review" => section.merge("answer_key" => bad_key) }) }
        .to raise_error(ProviderError::UnusableSectionError) { |error| expect(error.code).to eq("code_review.pr_review_key_invalid") }
    end
  end

  describe "evidence quotes after ingest re-indents the code" do
    let(:spaced) do
      section.merge("file_1_code" => "def available?\n  slots.any? {|s| s[:open]}\nend", "file_1_changed" => [ "slots.any? {|s| s[:open]}" ])
    end

    def with_quote(quote)
      spaced.merge("answer_key" => spaced.fetch("answer_key").merge("evidence" => [ { "path" => "app/services/availability.rb", "quote" => quote } ]))
    end

    it "accepts a quote whose spacing differs from the formatted line, as changed-line quotes do" do
      allow(CodeFormat).to receive(:all).and_call_original
      stored = ingest_review({ "code_review" => with_quote("slots.any? {|s| s[:open]}") })

      expect(stored.fetch("file_1_code")).to include("slots.any? { |s| s[:open] }")
      expect(stored.dig("answer_key", "evidence", 0, "quote")).to eq("slots.any? {|s| s[:open]}")
    end

    it "still refuses a quote of part of a line or of a line the code does not show" do
      [ "slots.any?", "slots.none? { |s| s[:open] }" ].each do |quote|
        expect { ingest_review({ "code_review" => with_quote(quote) }) }
          .to raise_error(ProviderError::UnusableSectionError) { |error| expect(error.code).to eq("code_review.pr_review_key_invalid") }
      end
    end
  end

  describe "the failed check a refusal names" do
    def key_with(**changes) = section.merge("answer_key" => section.fetch("answer_key").merge(changes.transform_keys(&:to_s)))

    def behavior_with(**changes) = key_with(behavior: section.dig("answer_key", "behavior").merge(changes.transform_keys(&:to_s)))

    def evidence(*entries) = key_with(evidence: entries)

    let(:quoted) { section.dig("answer_key", "evidence", 0) }

    def refusal(candidate, target: "acceptable")
      ingest_review({ "code_review" => candidate }, pr_review_target: target)
      nil
    rescue ProviderError::UnusableSectionError => error
      error
    end

    it "names one failure from the fixed list for each broken context and key check" do
      {
        section.merge("teaching_note" => "A hint.") => [ "pr_review_artifact_invalid", "unexpected_field" ],
        section.merge("scenario" => "s" * 401) => [ "pr_review_artifact_invalid", "scenario_unusable" ],
        section.merge("question" => "q" * 301) => [ "pr_review_artifact_invalid", "question_unusable" ],
        section.merge("concept" => []) => [ "pr_review_artifact_invalid", "concept_unusable" ],
        section.merge("requirements" => []) => [ "pr_review_artifact_invalid", "requirements_unusable" ],
        section.merge("file_2_path" => "spec/services/booking_spec.rb") => [ "pr_review_artifact_invalid", "files_invalid" ],
        key_with(extra: "x") => [ "pr_review_key_invalid", "key_fields_wrong" ],
        key_with(case: "flawed") => [ "pr_review_key_invalid", "case_mismatch" ],
        key_with(reason: "r" * 401) => [ "pr_review_key_invalid", "reason_unusable" ],
        evidence => [ "pr_review_key_invalid", "evidence_count_wrong" ],
        evidence(quoted, quoted, quoted) => [ "pr_review_key_invalid", "evidence_count_wrong" ],
        evidence(quoted.merge("line" => 2)) => [ "pr_review_key_invalid", "evidence_entry_malformed" ],
        evidence(quoted.merge("quote" => "q" * 241)) => [ "pr_review_key_invalid", "evidence_quote_unusable" ],
        evidence(quoted.merge("path" => "./app/services/booking.rb")) => [ "pr_review_key_invalid", "evidence_path_unknown" ],
        evidence(quoted.merge("quote" => "`#{quoted.fetch('quote')}`")) => [ "pr_review_key_invalid", "evidence_quote_unresolved" ],
        evidence(quoted, quoted) => [ "pr_review_key_invalid", "evidence_repeated" ],
        behavior_with(extra: "x") => [ "pr_review_key_invalid", "behavior_fields_wrong" ],
        behavior_with(requirement: "1") => [ "pr_review_key_invalid", "behavior_requirement_invalid" ],
        behavior_with(requirement: 2) => [ "pr_review_key_invalid", "behavior_requirement_invalid" ],
        behavior_with(expected: "e" * 81) => [ "pr_review_key_invalid", "behavior_outcome_unusable" ],
        behavior_with(observed: ":available") => [ "pr_review_key_invalid", "behavior_case_mismatch" ]
      }.each do |candidate, (code, failure)|
        error = refusal(candidate)

        expect([ error&.code, error&.failure ]).to eq([ "code_review.#{code}", failure ])
        expect(error.retry_cause).to eq("code_review.#{code}.#{failure}")
        expect(error.message).to end_with("(#{failure})")
        expect(kind.refusal_failures.fetch(code)).to include(failure)
      end
    end

    it "holds the key's results to its case, which a judge's reply is not held to" do
      two_requirements = behavior_with(requirement: 2).merge("requirements" => [ *section.fetch("requirements"), "Report an open slot." ])
      flawed = key_with(case: "flawed")
      {
        [ behavior_with(observed: "1 query, nil memoized"), "acceptable" ] => "behavior_case_mismatch",
        [ two_requirements, "acceptable" ] => "behavior_case_mismatch",
        [ flawed, "flawed" ] => "behavior_case_mismatch"
      }.each do |(candidate, target), failure|
        expect(refusal(candidate, target: target)&.failure).to eq(failure), "#{target}: #{candidate.dig('answer_key', 'behavior')}"
      end
    end

    it "words a refusal the same whichever case was requested" do
      %w[acceptable flawed].map do |target|
        broken = FakeService::PrReview.section(target).deep_dup.tap { |copy| copy["answer_key"]["reason"] = "r" * 401 }
        refusal(broken, target: target)
      end.then { |errors| expect(errors.map { |error| [ error.code, error.failure, error.message ] }.uniq.size).to eq(1) }
    end
  end

  it "checks the planted key's exact size apart from step keys stored beside it" do
    stored = ingest_review
    stepped = stored.merge("answer_key" => stored.fetch("answer_key").merge("parts" => { "part_2" => { "best" => "a", "why" => "W." } }))

    expect(ExerciseSection::CodeReview::PrReview.valid_key?(stepped, target: "acceptable")).to be(true)
    expect(ExerciseSection::CodeReview::PrReview.valid_key?(stepped.merge("answer_key" => stepped["answer_key"].merge("extra" => "x")),
                                                            target: "acceptable")).to be(false)
  end

  it "requires a trusted case target when Code Review is selected" do
    [ nil, "unknown" ].each do |target|
      expect { ingest_review(pr_review_target: target) }.to raise_error(ProviderError::InvalidResponseError)
    end
  end

  it "leaves weekday and weekend selection on the ordinary mode roll" do
    user = User.create!(email: "normal-plan@example.test")
    allow(WeightedRoll).to receive(:pick).and_call_original

    weekday = travel_to(Time.zone.local(2026, 10, 16, 9)) { DailyPlan.for(user, language: "ruby_rails") }
    weekend = travel_to(Time.zone.local(2026, 10, 17, 9)) { DailyPlan.for(user, language: "ruby_rails") }

    expect(weekday.code_review_mode).to be_in(DailyPlan::CODE_REVIEW_MODE_WEIGHTS.keys)
    expect(weekend.code_review_mode).to be_in(DailyPlan::CODE_REVIEW_MODE_WEIGHTS.keys)
  end

  it "accepts a selected review at every level and stamps the level it was pitched at" do
    KindDifficulty::LEVELS.each do |rung|
      expect(ingest_review(pitched_at: { "code_review" => rung })).to include(marker.merge("pitched_at" => rung))
    end
  end

  it "refuses a selected review outside the Ruby application scope" do
    [ { language: "javascript" }, { pitched_at: { "code_review" => "staff" } }, { pitched_at: nil },
      { code_review_files: 1..1 }, { code_review_files: 2..3 }, { code_review_source: Object.new } ].each do |options|
      expect { ingest_review(**options) }.to raise_error(ProviderError::InvalidResponseError)
    end
  end

  it "gives PR Review its own two-file range at every level, while other modes keep the level's range" do
    KindDifficulty::LEVELS.each do |rung|
      expect(kind.file_range(files: :multi, rung: rung, mode: :pr_review)).to eq(kind::PrReview::FILE_RANGE)
      expect(kind.file_range(files: :single, rung: rung, mode: :pr_review)).to eq(kind::PrReview::FILE_RANGE)
      expect(kind.file_range(files: :multi, rung: rung, mode: :application_code)).to eq(kind::MULTI_FILE_RANGES.fetch(rung))
    end
  end

  it "draws a PR Review target on an eligible application-code day at every level" do
    allow(WeightedRoll).to receive(:pick).with(kind::PrReview::SELECTION_WEIGHTS).and_return("flawed")
    plan = plan_for(code_review_mode: :application_code, code_review_source: nil, code_review_files: :single)

    KindDifficulty::LEVELS.each do |rung|
      variant = kind.select_delivery_variant(plan: plan, language: "ruby_rails", rung: rung)
      expect(variant).to have_attributes(code_review_mode: :pr_review, pr_review_target: "flawed")
      expect(kind.select_delivery_variant(plan: plan, language: "javascript", rung: rung)).to eq(plan)
    end
  end

  it "keeps the mid-level difficulty wording and gives each other level its own expectation" do
    expectations = KindDifficulty::LEVELS.index_with { |rung| kind.difficulty_definition(rung: rung, mode: :pr_review) }

    expect(expectations.fetch("mid_level").expectation)
      .to eq("Trace the behavior across both files, evaluate it against the requirements, and support a review disposition.")
    expect(expectations.values.map(&:expectation).uniq.size).to eq(KindDifficulty::LEVELS.size)
    expect(expectations.transform_values(&:rung)).to eq(KindDifficulty::LEVELS.index_with(&:itself))
  end

  it "leaves a stored PR Review section on the ordinary Code Review definition, since only generation reads PR Review's" do
    expect(kind.difficulty_definition(rung: "junior", section: ingest_review)).to eq(kind.difficulty_definition(rung: "junior"))
  end

  it "says two files or both files in its prompts only while its file range is exactly two" do
    stored = section.merge(marker, "pitched_at" => "mid_level")
    texts = [
      kind::PrReview::Generation.guidance(vocabulary: [ "naming" ], target: "flawed"),
      *kind::PrReview::RUNG_GUIDANCE.values,
      PrReviewPrompt.judge(section: stored, attachment: "", rung: "mid_level").fetch(:system),
      PrReviewPrompt.grading(key: "code_review", section: stored)
    ]

    expect(texts).to all(match(/\b(?:two|both)\b/))
    expect(kind::PrReview::FILE_RANGE).to eq(2..2)
  end

  it "reads its requirement and evidence counts from the ranges the prompt states" do
    two_requirements = section.merge("requirements" => [ "One requirement.", "Another requirement." ])
    expect(ingest_review({ "code_review" => two_requirements })).to be_present

    stub_const("ExerciseSection::CodeReview::PrReview::REQUIREMENT_COUNT", 1..1)
    stub_const("ExerciseSection::CodeReview::PrReview::EVIDENCE_COUNT", 2..2)
    [ two_requirements, section ].each do |candidate|
      expect { ingest_review({ "code_review" => candidate }) }.to raise_error(ProviderError::UnusableSectionError)
    end
  end

  it "refuses malformed artifacts instead of shipping ordinary Code Review" do
    [
      marker, { "requirements" => [] }, { "requirements" => [ " " ] },
      { "requirements" => Array.new(4, "A requirement") }, { "scenario" => " " }, { "concept" => [] },
      { "file_2_path" => section.fetch("file_1_path") }, { "file_2_code" => nil },
      { "file_1_changed" => [], "file_1_changed_lines" => [ 2 ] },
      { "file_3_path" => "extra.rb" }, { "purpose" => "a bug hunt" }
    ].each do |changes|
      expect { ingest_review({ "code_review" => section.merge(changes) }) }.to raise_error(ProviderError::UnusableSectionError)
    end
  end
end
