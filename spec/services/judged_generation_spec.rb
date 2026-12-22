require "rails_helper"

# Plain callables, since the pipeline reaches a provider only through JudgedGeneration::Provider.
RSpec.describe JudgedGeneration do
  let(:draft_type) { Struct.new(:problem_set, :plan, :kinds, :difficulty, :kind_rungs, :unusable_sections, :schedule_context, :draft_model, :reminders, keyword_init: true) }
  let(:due_check) { Struct.new(:concept) }

  let(:user) { User.new(id: 42, skill_level: "senior") }
  let(:kinds) { [ ExerciseSection::CodeReview, ExerciseSection::Pattern, ExerciseSection::Challenge ] }
  let(:drafted) do
    {
      "code_review" => { "concept" => "n_plus_one", "question" => "What is wrong?", "snippet" => "code" },
      "pattern"     => { "concept" => "service_objects", "question" => "Which pattern?" },
      "challenge"   => { "concept" => "memoization", "question" => "Implement it" },
      "architecture" => { "concept" => "extra", "question" => "never planned" }
    }
  end
  let(:daily_kinds) { DailyKinds::DEFAULT }
  let(:plan) do
    plan_for(daily_kinds: daily_kinds, due_checks: [ due_check.new("service_objects") ], fourth_due_checks: [],
             reinforcement: [ { concept: "memoization" } ], fourth_reinforcement: nil)
  end
  let(:draft) { draft_type.new(problem_set: drafted, plan: plan, kinds: kinds, difficulty: KindDifficulty.none, kind_rungs: KindDifficulty.none.rungs(skill_level: user.skill_level)) }
  let(:finished) { [] }
  let(:finish) { ->(set, **logs) { finished << [ set, logs ] } }
  let(:judged_calls) { [] }
  let(:demand_requests) { [] }
  let(:retry_calls) { [] }
  let(:retry_causes) { [] }
  let(:verdicts) { Hash.new { |hash, key| hash[key] = [ { "status" => "keep" } ] } }
  let(:retried_sections) { {} }

  it "stores grounded demand only for the final kept task without another judge call" do
    drafted["code_review"]["snippet"] = "orders.each { |order| order.customer.name }"
    verdicts["code_review"] = [ { "status" => "keep", "demand" => { "status" => "matches",
      "artifact_quote" => "order.customer.name", "reason" => "The task requires reasoning about the stated constraint." } } ]
    result = run
    expect(result.plan_notes.dig("demand_judgments", "code_review")).to include("status" => "matches", "rung" => "senior")
    expect(judged_calls.size).to eq(kinds.size)
    expect(demand_requests).to contain_exactly("code_review", "challenge")
    expect(result.problem_set.to_json).not_to include("artifact_digest", "demand_judgments")
  end

  it "captures an implementation task beside independently bound code-review evidence" do
    drafted["challenge"] = { "question" => "Return unique identifiers without changing the input.",
      "starter_code" => "def unique_ids(records)\nend", "concept" => "memoization", "answer_key" => { "solution" => "PRIVATE CHALLENGE KEY" } }
    drafted["code_review"]["snippet"] = "orders.each { |order| order.customer.name }"
    verdicts["challenge"] = [ { "status" => "keep", "demand" => { "status" => "matches", "artifact_quote" => "without changing the input",
      "reason" => "The implementation must preserve caller data while deriving unique identifiers." } } ]
    verdicts["code_review"] = [ { "status" => "keep", "demand" => { "status" => "below", "artifact_quote" => "order.customer.name",
      "reason" => "The public task requires a local association trace." } } ]
    result = run
    expect(result.plan_notes.fetch("demand_modes")).to eq("challenge" => "challenge", "code_review" => "application_code")
    section = result.problem_set.fetch("challenge")
    saved = result.plan_notes.fetch("demand_judgments").fetch("challenge")
    expect(DemandJudgment.verified(saved, kind: ExerciseSection::Challenge, section: section, rung: "senior", notes: result.plan_notes)).to eq(saved)
    expect(DemandJudgment.verified(saved, kind: ExerciseSection::Challenge, section: section.merge("question" => "Different requirements."), rung: "senior", notes: result.plan_notes)).to be_nil
    expect(judged_calls.size).to eq(kinds.size)
  end

  it "keeps an ordinary challenge edit without attaching its earlier demand observation" do
    drafted["challenge"]["question"] = "Return unique identifiers without changing the input."
    verdicts["challenge"] = [ { "status" => "edit", "issues" => [ { "type" => "padding", "evidence" => "question" } ],
      "fields" => { "question" => "Return unique identifiers while preserving the caller's input." },
      "demand" => { "status" => "matches", "artifact_quote" => "unique identifiers",
        "reason" => "The implementation must preserve caller data while deriving unique identifiers." } } ]
    result = run
    expect(result.problem_set.dig("challenge", "question")).to eq("Return unique identifiers while preserving the caller's input.")
    expect(result.plan_notes.fetch("demand_judgments", {})).not_to have_key("challenge")
    expect(result.plan_notes.fetch("demand_modes", {})).not_to have_key("challenge")
  end

  it "keeps the existing challenge fallback without a demand observation" do
    verdicts["challenge"] = [ ProviderError::TimeoutError.new("slow") ]
    allow(Rails.logger).to receive(:warn)
    result = run
    expect(result.problem_set.fetch("challenge")).to eq(drafted.fetch("challenge"))
    expect(result.outcomes.fetch("challenge")).to include(fallback: "timeout", dropped: false)
    expect(result.plan_notes.fetch("demand_judgments", {})).not_to have_key("challenge")
    expect(result.plan_notes.fetch("demand_modes", {})).not_to have_key("challenge")
  end

  context "with an ordinary plan review alongside code review" do
    let(:kinds) { super() + [ ExerciseSection::PlanReview ] }

    before do
      drafted["plan_review"] = { "plan_excerpt" => "Copy private records into the public database before removing sensitive fields.",
        "question" => "Evaluate the proposed sequence.", "concept" => "unflagged_behavior_change", "answer_key" => { "flaws" => [ { "flaw" => "PRIVATE KEY" } ] } }
      verdicts["plan_review"] = [ { "status" => "keep", "demand" => { "status" => "matches", "artifact_quote" => "public database",
        "reason" => "The task requires tracing the privacy consequence of the proposed sequence." } } ]
    end

    it "skips the extra call when ingest omitted the optional key" do
      drafted.fetch("plan_review").delete("answer_key")
      expect(run.problem_set).to have_key("plan_review")
      expect(checked).to be_empty
    end

    context "when the plan reference fails" do
      let(:reference_result) { false }

      it "drops only the plan and discards its demand observation" do
        result = run
        expect(result.dropped_sections).to eq([ "plan_review" ])
        expect(result.problem_set.keys).to contain_exactly("challenge", "pattern", "code_review")
        expect(result.plan_notes.dig("demand_judgments", "plan_review")).to be_nil
        expect(result.outcomes.fetch("plan_review")).to include(reference_check: :reject, dropped: true)
      end
    end

    it "captures each kind's own mode and public evidence in the final set" do
      result = run
      expect(checked).to eq([ drafted.fetch("plan_review") ])
      saved = result.plan_notes.fetch("demand_judgments").fetch("plan_review")
      expect(result.plan_notes.fetch("demand_modes")).to eq("plan_review" => "plan_review")
      expect(DemandJudgment.verified(saved, kind: ExerciseSection::PlanReview, section: result.problem_set.fetch("plan_review"), rung: "senior", notes: result.plan_notes)).to eq(saved)
      expect(judged_calls.size).to eq(kinds.size)
    end
  end

  %i[test_file schema_review].each do |mode|
    context "when the captured review mode is #{mode}" do
      let(:plan) { super().with(code_review_mode: mode) }

      it "persists evidence bound to the captured review mode" do
        drafted["code_review"]["snippet"] = "orders.each { |order| order.customer.name }"
        verdicts["code_review"] = [ { "status" => "keep", "demand" => { "status" => "matches",
          "artifact_quote" => "order.customer.name", "reason" => "The task requires reasoning about the stated constraint." } } ]
        result = run
        expect(result.plan_notes.dig("demand_judgments", "code_review", "mode")).to eq(mode.to_s)
        expect(result.plan_notes.dig("demand_modes", "code_review")).to eq(mode.to_s)
        expect(demand_requests).to contain_exactly("code_review", "challenge")
      end
    end
  end

  it "requests and persists grounded demand for a source-backed application snippet" do
    drafted["code_review"].merge!("snippet" => "orders.each { |order| order.customer.name }", "source" => "curated/source.rb", "scenario" => "Review the public application snippet.")
    verdicts["code_review"] = [ { "status" => "keep", "demand" => { "status" => "matches",
      "artifact_quote" => "order.customer.name", "reason" => "The task requires reasoning about the stated constraint." } } ]
    result = run
    expect(result.plan_notes.dig("demand_judgments", "code_review")).to include("status" => "matches", "mode" => "application_code")
    expect(demand_requests).to contain_exactly("code_review", "challenge")
  end

  it "omits a demand claim on an edited artifact without weakening the ordinary edit" do
    drafted["code_review"]["snippet"] = "orders.each { |order| order.customer.name }"
    verdicts["code_review"] = [ { "status" => "edit", "issues" => [ { "type" => "padding", "evidence" => "question" } ],
      "fields" => { "question" => "Explain the changed task." }, "demand" => { "status" => "matches",
      "artifact_quote" => "order.customer.name", "reason" => "The task requires reasoning about the stated constraint." } } ]
    result = run
    expect(result.problem_set.dig("code_review", "question")).to eq("Explain the changed task.")
    expect(result.plan_notes).not_to have_key("demand_judgments")
  end

  it "binds retry observations to the replacement rather than the rejected task" do
    original = drafted.fetch("code_review")
    replacement = original.merge("snippet" => "users.each { |user| user.profile.name }")
    verdicts["code_review"] = [ { "status" => "reject", "principle" => "underdetermined", "evidence" => "task", "reason" => "Missing facts" },
      { "status" => "keep", "demand" => { "status" => "below", "artifact_quote" => "user.profile.name",
        "reason" => "The replacement task requires a local association trace." } } ]
    retried_sections["code_review"] = replacement
    result = run
    observation = result.plan_notes.dig("demand_judgments", "code_review")
    expect(observation).to include("status" => "below", "artifact_quote" => "user.profile.name")
    expect(DemandJudgment.verified(observation, kind: ExerciseSection::CodeReview, section: replacement, rung: "senior", notes: result.plan_notes)).to eq(observation)
    expect(DemandJudgment.verified(observation, kind: ExerciseSection::CodeReview, section: original, rung: "senior", notes: result.plan_notes)).to be_nil
  end

  describe "the reminders a section claims it used" do
    let(:kinds) { [ ExerciseSection::Pattern ] }
    let(:offer) do
      ReminderOffer.new("pattern", [
        { id: 71, kind: "misconception", concept: "service_objects", bucket: "ruby_rails", term: nil, label: "Said a service object caches.", expires_on: Date.current },
        { id: 72, kind: "term", concept: "service_objects", bucket: "ruby_rails", term: "side effect", label: "Asked what a side effect is.", expires_on: Date.current }
      ])
    end

    before do
      draft.reminders = offer
      drafted["pattern"].merge!("question" => "Which side effect moves?", "reminders_used" => %w[R1 R2])
    end

    it "hands the used reminders on beside the set, never inside it, the judge's section, the logs or the solves" do
      result = run

      expect(result.reminders).to have_attributes(offered: 2, ids: [ 71, 72 ])
      expect(result.problem_set.fetch("pattern")).not_to have_key("reminders_used")
      expect(judged_calls.map { |call| call[2].to_json }.join).not_to match(/reminders_used|Said a service object|R1/)
      expect([ finished, result.outcomes, result.plan_notes ].to_json).not_to match(/reminders_used|Said a service object/)
    end

    it "replaces a rejected draft's claim with the retry's" do
      verdicts["pattern"] = [ reject, { "status" => "keep" } ]
      retried_sections["pattern"] = drafted["pattern"].merge("question" => "Which side effect goes?", "reminders_used" => %w[R2])

      expect(run.reminders.ids).to eq([ 72 ])
    end

    it "drops the draft's claim when the retry makes none" do
      verdicts["pattern"] = [ reject, { "status" => "keep" } ]
      retried_sections["pattern"] = drafted["pattern"].except("reminders_used")

      expect(run.reminders).to have_attributes(offered: 2, ids: [])
    end

    it "no longer counts a term the judge's edit removed" do
      verdicts["pattern"] = [ { "status" => "edit", "issues" => [ { "type" => "padding", "evidence" => "question" } ], "fields" => { "question" => "What moves?" } } ]

      expect(run.reminders.ids).to eq([ 71 ])
    end

    context "when the section is dropped beside one that ships" do
      let(:kinds) { [ ExerciseSection::Pattern, ExerciseSection::Challenge ] }

      it "counts nothing as used" do
        verdicts["pattern"] = [ reject ]

        result = run
        expect(result.dropped_sections).to eq(%w[pattern])
        expect(result.reminders).to have_attributes(offered: 2, ids: [])
      end
    end

    it "carries nothing when the draft was offered nothing" do
      draft.reminders = nil
      drafted["pattern"].delete("reminders_used")

      expect(run.reminders).to be_nil
    end
  end

  let(:checked) { [] }
  let(:reference_result) { true }

  describe "private reference checks" do
    let(:kinds) { [ ExerciseSection::SystemDesign ] }
    let(:original) { { "concept" => "failure_recovery", "question" => "Design a receipt service.",
      "answer_key" => { "reference_design" => "Record the receipt before acknowledging it." } } }
    let(:drafted) { { "system_design" => original } }

    it "checks only the final replacement after the public judge edits it" do
      verdicts["system_design"] = [ reject, { "status" => "edit", "issues" => [ { "type" => JudgeVerdict::ISSUE_TYPES.first,
        "evidence" => "Retried" } ], "fields" => { "question" => "Design the receipt service." } } ]
      result = run
      expect(checked).to eq([ result.problem_set.fetch("system_design") ])
      expect(checked.sole.fetch("question")).to eq("Design the receipt service.")
      expect(judged_calls.size).to eq(2)
      expect(retry_calls.size).to eq(1)
    end

    it "avoids paying for a reference when public judgment exhausts its retries" do
      verdicts["system_design"] = [ reject ]
      expect { run }.to raise_error(ProviderError::AllSectionsRejectedError)
      expect(checked).to be_empty
    end

    [ false, JudgeVerdict::Invalid.new("private response"), ProviderError::TimeoutError.new("private timeout") ].each do |failure|
      context "when the reference fails with #{failure.class}" do
        let(:reference_result) { failure }

        it "drops the candidate without starting another generation cycle" do
          expect { run }.to raise_error(ProviderError::AllSectionsRejectedError)
          expect(checked).to eq([ original ])
          expect(retry_calls).to be_empty
        end
      end
    end

    context "with a denied model" do
      let(:reference_result) { ProviderError::BillingError.new("billing") }

      it "propagates an explicit route failure" do
        expect { run(explicit_routes: true) }.to raise_error(ProviderError::BillingError)
      end
    end
  end

  let(:providers) do
    lambda do
      JudgedGeneration::Provider.new(
        check_reference: lambda { |_, _, section|
          checked << section
          raise reference_result if reference_result.is_a?(Exception)

          reference_result
        },
        judge_section: lambda { |judged_user, kind, section, rung:, locked:, assess_demand: false, demand_mode: nil|
          judged_calls << [ judged_user, kind.key, section, rung, locked ]
          demand_requests << kind.key if assess_demand
          reply = verdicts[kind.key].length > 1 ? verdicts[kind.key].shift : verdicts[kind.key].first
          raise reply if reply.is_a?(Exception)

          JudgeVerdict.parse(reply, kind: kind, section: section, rung: rung, assess_demand: assess_demand, demand_mode: demand_mode)
        },
        retry_section: lambda { |retry_draft, kind, concept, cause|
          retry_calls << [ retry_draft, kind.key, concept ]
          retry_causes << cause
          reply = retried_sections.fetch(kind.key) { drafted[kind.key].merge("question" => "Retried") }
          reply = reply.length > 1 ? reply.shift : reply.first if reply.is_a?(Array)
          raise reply if reply.is_a?(Exception)

          reply
        },
        judge_identity: { judge_provider: "anthropic", judge_model: "judge-model" }
      )
    end
  end

  def reject(principle = "scope_mismatch")
    { "status" => "reject", "principle" => principle, "evidence" => "quoted", "reason" => "because" }
  end

  def run(**options) = described_class.call(user: user, draft: draft, providers: providers, finish: finish, **options)

  describe "an explicitly targeted draft" do
    let(:kinds) { [ ExerciseSection::CodeReview ] }
    let(:source) do
      Struct.new(:user_id, :response_id, :section_key, :criterion, :criterion_version, :finding_key, :artifact_quote, :concept).new(
        user.id, 18, "code_review", "per_parent_association_query", 1, "recorded-source", "customer.location", "n_plus_one")
    end
    let(:finding) { FindingJudgment.new(source, prior_section: { "snippet" => "customers.each { |customer| puts customer.location }" }) }
    let(:artifact) { "rows.map { |row| row.account.name }" }
    let(:quote) { "row.account.name" }
    let(:observed) { JudgeVerdict.new(status: :keep, finding_criterion: source.criterion, finding_quote: quote) }
    let(:providers) do
      -> { JudgedGeneration::Provider.new(
        judge_section: ->(*, prior_finding_artifact:, **) { raise "missing public source" unless prior_finding_artifact; observed },
        retry_section: ->(*) { nil }, judge_identity: { judge_provider: "fake", judge_model: "fake" }) }
    end

    before { drafted["code_review"]["snippet"] = artifact }

    it "asks the finding judge alone for a kind with no judge of its own" do
      asked = 0
      counted = -> { JudgedGeneration::Provider.new(judge_section: ->(*, **) { asked += 1; observed }, retry_section: ->(*) { nil }, judge_identity: {}) }
      described_class.call(user: user, draft: draft, providers: counted, finish: finish, finding: finding)
      expect(asked).to eq(1)
    end

    it "returns its verified observation separately from the fresh public section" do
      result = run(finding: finding)
      expect(result.finding_target).to include("finding_key" => source.finding_key, "artifact_quote" => quote,
        "artifact_digest" => FindingJudgment.digest(result.problem_set.fetch("code_review")))
      expect(result.problem_set.to_s).not_to include(source.finding_key)
      expect(result.outcomes.to_s).not_to include(quote)
    end

    context "when the judge kept the exercise without identifying the requested mechanism" do
      let(:observed) { JudgeVerdict.new(status: :keep, finding_criterion: "committing_partial_writes", finding_quote: quote) }

      it "cannot deliver a target" do
        expect { run(finding: finding) }.to raise_error(ProviderError::AllSectionsRejectedError)
      end
    end

    context "when the new code merely renames identifiers" do
      let(:artifact) { "rows.each { |row| puts row.ledger }" }
      let(:quote) { "row.ledger" }

      it "rejects the near-copy even when the judge accepted it" do
        expect { run(finding: finding) }.to raise_error(ProviderError::AllSectionsRejectedError)
      end
    end

    context "when the judge failed on an otherwise shippable single-file exercise" do
      let(:observed) { raise JudgeVerdict::Invalid, "unavailable" }

      it "withholds the unverified exercise" do
        expect { run(finding: finding) }.to raise_error(ProviderError::AllSectionsRejectedError)
      end
    end
  end

  describe "a Debugging draft with a finding target" do
    let(:kinds) { [ ExerciseSection::Debugging ] }
    let(:daily_kinds) { kinds }
    let(:symptom) { "Ticket 88 sent the welcome email twice, four seconds apart, to the same address." }
    let(:quote) { "sent the welcome email twice, four seconds apart" }
    let(:drafted) { { "debugging" => { "concept" => "duplicate_side_effect", "question" => "What would you check first?", "symptom" => symptom } } }
    let(:source) do
      Struct.new(:user_id, :response_id, :section_key, :criterion, :criterion_version, :finding_key, :artifact_quote, :concept).new(
        user.id, 18, "debugging", "repeat_not_ruled_out", 1, "recorded-source", "two successful charges", "duplicate_side_effect")
    end
    let(:finding) { FindingJudgment.new(source, prior_section: { "symptom" => "Order 4471 shows two successful charges of $38.00." }) }
    let(:own_verdicts) { [ { "status" => "keep", "reason" => "The case holds together." } ] }
    let(:finding_verdict) { JudgeVerdict.new(status: :keep, finding_criterion: source.criterion, finding_quote: quote) }
    let(:asked) { [] }
    let(:providers) do
      lambda do
        JudgedGeneration::Provider.new(
          judge_section: lambda { |_user, kind, section, prior_finding_artifact: nil, **|
            asked << (prior_finding_artifact ? :finding : :debugging)
            next finding_verdict if prior_finding_artifact

            JudgeVerdict.parse(own_verdicts.length > 1 ? own_verdicts.shift : own_verdicts.first, kind: kind, section: section)
          },
          retry_section: ->(_draft, _kind, _concept, cause) { retry_causes << cause; nil },
          judge_identity: { judge_provider: "fake", judge_model: "fake" })
      end
    end

    before { allow(Rails.logger).to receive(:warn) }

    it "delivers the target only once both the Debugging judge and the finding judge keep the case" do
      result = run(finding: finding)

      expect(asked).to eq(%i[debugging finding])
      expect(result.finding_target).to include("criterion" => source.criterion, "artifact_quote" => quote)
      expect(result.problem_set.fetch("debugging")).to include("symptom" => symptom)
    end

    it "rejects the case when the Debugging judge finds a defect, though the finding judge would keep it" do
      own_verdicts.replace([ { "status" => "reject", "defect" => "stage_one_leaks_cause", "evidence" => "the symptom", "reason" => "It names the cause." } ])

      expect { run(finding: finding) }.to raise_error(ProviderError::AllSectionsRejectedError)
      expect(asked).to eq(%i[debugging])
      expect(retry_causes).to eq([ "debugging.stage_one_leaks_cause" ])
    end

    context "when the finding judge rejects a case the Debugging judge kept" do
      let(:finding_verdict) { JudgeVerdict.new(status: :reject, principle: "scope_mismatch") }

      it "rejects the case" do
        expect { run(finding: finding) }.to raise_error(ProviderError::AllSectionsRejectedError)
        expect(asked).to eq(%i[debugging finding])
      end
    end
  end

  it "stops when the configured judge reports that its model is unavailable" do
    verdicts["pattern"] = [ ProviderError::ModelUnavailableError.new ]

    expect { run }.to raise_error(ProviderError::ModelUnavailableError)
    expect(retry_calls).to be_empty
    expect(finished).to be_empty
  end

  it "stops when the configured drafting model disappears before a retry" do
    verdicts["pattern"] = [ reject ]
    retried_sections["pattern"] = ProviderError::ModelUnavailableError.new

    expect { run }.to raise_error(ProviderError::ModelUnavailableError)
    expect(finished).to be_empty
  end

  [ ProviderError::AuthenticationError, ProviderError::BillingError, ProviderError::UnsupportedRouteError ].each do |failure|
    it "aborts explicit judging on a hard route error (#{failure.name}) without losing attribution" do
      error = failure.new
      error.provider = "anthropic"
      error.purpose = "judge_section"
      verdicts["pattern"] = [ error ]

      expect { run(explicit_routes: true) }.to raise_error(failure) do |raised|
        expect(raised).to equal(error)
        expect(raised).to have_attributes(provider: "anthropic", purpose: "judge_section")
      end
      expect(retry_calls).to be_empty
      expect(finished).to be_empty
    end

    it "aborts an explicit rejected-section retry on a hard route error (#{failure.name})" do
      verdicts["pattern"] = [ reject ]
      retried_sections["pattern"] = failure.new

      expect { run(explicit_routes: true) }.to raise_error(failure)
      expect(finished).to be_empty
    end
  end

  it "keeps the Provider defaults fallback after a judge rejects its credential" do
    verdicts["pattern"] = [ ProviderError::AuthenticationError.new ]

    expect(run.problem_set).to have_key("pattern")
  end

  it "keeps the transient explicit judge fallback within existing section rules" do
    verdicts["pattern"] = [ ProviderError::TimeoutError.new ]

    expect(run(explicit_routes: true).problem_set).to have_key("pattern")
  end

  describe "bounded PR Review admission" do
    let(:plan) { super().with(code_review_mode: :pr_review, pr_review_target: case_class) }
    let(:kinds) { [ ExerciseSection::CodeReview, ExerciseSection::Pattern ] }
    let(:witness) { { "path" => "app/services/booking.rb", "quote" => booking_result } }
    let(:booking_result) { "availability.available? ? :available : :unavailable" }
    let(:case_class) { "acceptable" }
    let(:observed) { ":unavailable" }
    let(:behavior) { { "requirement" => 1, "expected" => ":unavailable", "observed" => observed } }
    let(:drafted) do
      {
        "code_review" => { "review_variant" => "pr_review", "concept" => "service_objects", "scenario" => "Report availability.",
          "question" => "Trace the behavior and support a disposition.", "requirements" => [ "Report unavailability when no slot remains." ],
          "file_1_path" => "app/services/availability.rb", "file_1_code" => "def available?\n  slots.any?\nend",
          "file_2_path" => "app/services/booking.rb", "file_2_code" => "def status\n  #{booking_result}\nend",
          "answer_key" => { "case" => case_class, "reason" => "PRIVATE_KEY_SENTINEL", "evidence" => [ witness ], "behavior" => behavior } },
        "pattern" => { "concept" => "service_objects", "question" => "Which pattern?" }
      }
    end

    def blind_review(case_name = case_class, **extras)
      { "status" => "keep", "case" => case_name, "reason" => "PRIVATE_JUDGMENT_SENTINEL",
        "evidence" => [ witness ], "behavior" => behavior.merge(
          "observed" => (case_name == "acceptable" ? ":unavailable" : ":available")) }.merge(extras.stringify_keys)
    end

    it "admits a supported clean change without storing its private judgment in diagnostics" do
      verdicts["code_review"] = [ blind_review ]

      result = run

      expect(result.problem_set["code_review"]).to eq(drafted["code_review"])
      expect(result.outcomes["code_review"].to_json).not_to include("PRIVATE_", "acceptable", booking_result)
      expect(retry_calls).to be_empty
    end

    it "admits a clean change whose judge words the two results differently from each other and from the key" do
      differing = behavior.merge("expected" => "1 status for 0 slots", "observed" => "status reads unavailable")
      verdicts["code_review"] = [ blind_review(behavior: differing) ]

      result = run

      expect(result.problem_set["code_review"]).to eq(drafted["code_review"])
      expect(result.dropped_sections).to be_empty
      expect(retry_calls).to be_empty
    end

    context "when the proposed change has a demonstrated blocker" do
      let(:case_class) { "flawed" }
      let(:observed) { ":available" }
      let(:booking_result) { "availability.available? ? :unavailable : :available" }

      it "admits a matching independently supported blocker" do
        verdicts["code_review"] = [ blind_review ]

        expect(run.problem_set["code_review"]).to eq(drafted["code_review"])
      end

      it "admits a blocker whose case, requirement and citation agree though its results are worded differently" do
        reworded = behavior.merge("expected" => "status is :unavailable", "observed" => "returns :available instead")
        verdicts["code_review"] = [ blind_review(behavior: reworded) ]

        result = run

        expect(result.problem_set["code_review"]).to eq(drafted["code_review"])
        expect(retry_calls).to be_empty
        expect(result.outcomes["code_review"].to_json).not_to include("returns :available instead")
      end

      it "admits an edit whose confirming keep words the results differently" do
        reworded = behavior.merge("expected" => "status is :unavailable", "observed" => "returns :available instead")
        edit = blind_review(status: "edit", issues: [ { "type" => "padding", "evidence" => "padded text" } ],
          fields: { "scenario" => "Show the outcome of the service call." })
        verdicts["code_review"] = [ edit, blind_review(behavior: reworded) ]

        expect(run.problem_set.dig("code_review", "scenario")).to eq("Show the outcome of the service call.")
      end

      it "rejects a claimed blocker whose evidence disagrees with the key" do
        unrelated = { "path" => "app/services/availability.rb", "quote" => "slots.any?" }
        verdicts["code_review"] = [ blind_review(evidence: [ unrelated ]) ]

        result = run

        expect(result.dropped_sections).to eq([ "code_review" ])
        expect(retry_calls.size).to eq(2)
      end
    end

    it "uses bounded retries for material disagreement and retains unrelated sections" do
      verdicts["code_review"] = [ blind_review("flawed") ]

      result = run

      expect(result.problem_set.keys).to eq([ "pattern" ])
      expect(result.dropped_sections).to eq([ "code_review" ])
      expect(retry_calls.size).to eq(2)
      expect(result.outcomes["code_review"].to_json).not_to include("PRIVATE_", "flawed", booking_result)
    end

    it "does not share an ambiguous judge verdict's private explanation with retries or diagnostics" do
      ambiguous = reject("underdetermined").merge("reason" => "PRIVATE_JUDGMENT_SENTINEL", "evidence" => "PRIVATE_EVIDENCE_SENTINEL")
      verdicts["code_review"] = [ ambiguous, blind_review ]

      result = run

      expect(result.problem_set).to have_key("code_review")
      expect(retry_causes).to eq([ "underdetermined" ])
      expect(result.outcomes["code_review"].to_json).not_to include("PRIVATE_")
    end

    it "logs which check an ungrounded assessment failed, with no key or reply text" do
      logged = []
      allow(Rails.logger).to receive(:warn) { |message| logged << message }
      verdicts["code_review"] = [ blind_review(evidence: [ witness.merge("quote" => "PRIVATE_QUOTE_SENTINEL") ]) ]

      result = run

      expect(result.problem_set.keys).to eq([ "pattern" ])
      expect(logged.grep(/judge_fallback/)).to eq([
        "[judge_fallback] user=42 section=code_review reason=invalid_output: invalid or ungrounded PR Review assessment (evidence_quote_unresolved)"
      ])
    end

    it "does not ship when the judge is unavailable" do
      verdicts["code_review"] = [ ProviderError::InvalidResponseError.new("Unavailable") ]

      expect(run.problem_set.keys).to eq([ "pattern" ])
    end

    it "rejudges an edit before accepting revised prose" do
      revised = "Show the outcome of the service call."
      edit = blind_review(status: "edit", issues: [ { "type" => "padding", "evidence" => "padded text" } ],
        fields: { "scenario" => revised })
      verdicts["code_review"] = [ edit, blind_review ]

      expect(run.problem_set.dig("code_review", "scenario")).to eq(revised)
      expect(judged_calls.count { |call| call[1] == "code_review" }).to eq(2)
    end

    it "uses only one extra edit confirmation across the original review and its retries" do
      edit = blind_review(status: "edit", issues: [ { "type" => "padding", "evidence" => "padded text" } ],
        fields: { "scenario" => "Rewritten." })
      verdicts["code_review"] = [ edit, reject("underdetermined"), edit, blind_review ]

      result = run

      expect(result.problem_set.dig("code_review", "question")).to eq("Retried")
      expect(result.outcomes.fetch("code_review")).to include(status: :keep, retries: 2)
      expect(judged_calls.count { |call| call[1] == "code_review" }).to eq(4)
    end

    context "when another section uses the extra edit confirmation" do
      let(:kinds) { super() + [ ExerciseSection::DesignComparison ] }
      let(:drafted) do
        super().merge("design_comparison" => { "scenario" => "Comparison.",
          "answer_key" => { "better" => "a" } })
      end

      it "shares the one confirmation across the initial phase and PR Review retries" do
        verdicts["design_comparison"] = [
          { "status" => "edit", "better" => "a", "issues" => [ { "type" => "padding", "evidence" => "padded prose" } ],
            "fields" => { "scenario" => "Shorter comparison." } },
          { "status" => "keep", "better" => "a" }
        ]
        edit = blind_review(status: "edit", issues: [ { "type" => "padding", "evidence" => "padded text" } ],
          fields: { "scenario" => "Rewritten." })
        verdicts["code_review"] = [ reject("underdetermined"), edit, blind_review ]

        result = run

        expect(result.problem_set.dig("design_comparison", "scenario")).to eq("Shorter comparison.")
        expect(result.problem_set.dig("code_review", "scenario")).to eq(drafted.dig("code_review", "scenario"))
        expect(result.outcomes.fetch("code_review")).to include(status: :keep, retries: 2)
      end
    end

    it "drops a materially disputed edit without delivering the unapproved original" do
      edit = blind_review(status: "edit", issues: [ { "type" => "leakage", "evidence" => "PRIVATE_JUDGMENT_SENTINEL" } ],
        fields: { "scenario" => "Rewritten." })
      verdicts["code_review"] = [ edit, reject("underdetermined") ]

      result = run

      expect(result.dropped_sections).to eq([ "code_review" ])
      expect(result.outcomes["code_review"].to_json).not_to include("PRIVATE_")
    end
  end

  it "preserves the draft's opaque captured context on the judged result" do
    context = Object.new.freeze
    draft.schedule_context = context

    expect(run.schedule_context).to equal(context)
  end

  it "judges only planned sections, at each kind's rung, and returns the existing JudgedSet" do
    judged = run

    expect(judged).to be_a(AiService::JudgedSet)
    expect(judged.problem_set.keys).to eq(%w[code_review pattern challenge])
    expect(judged.dropped_sections).to eq([])
    expect(judged.outcomes.values).to all(include(status: :keep, retries: 0, dropped: false, fallback: nil))
    expect(judged_calls.map { |call| call[1] }).to contain_exactly("code_review", "pattern", "challenge")
    expect(judged_calls).to all(satisfy { |call| call[0] == user && call[3] == "senior" && call[4] == false })
    expect(retry_calls).to be_empty
  end

  it "retries a rejection once through the provider with the draft's kind and concept" do
    verdicts["pattern"] = [ reject, { "status" => "keep" } ]

    judged = run

    expect(retry_calls).to eq([ [ draft, "pattern", "service_objects" ] ])
    expect(judged.problem_set["pattern"]["question"]).to eq("Retried")
    expect(judged.outcomes["pattern"]).to include(status: :keep, retries: 1, principle: "scope_mismatch",
                                                  retry_principle: [ nil ], retry_issues: [ [] ])
  end

  it "drops a section rejected on its last retry and hands the finish step what it carried" do
    verdicts["pattern"] = [ reject, reject("underdetermined") ]

    judged = run

    expect(judged.dropped_sections).to eq([ "pattern" ])
    expect(judged.problem_set).not_to have_key("pattern")
    expect(judged.outcomes["pattern"]).to include(status: :reject, dropped: true, retry_principle: [ "underdetermined" ])
    set, logs = finished.sole
    expect(set).to equal(judged.problem_set)
    expect(logs).to eq(
      dropped_concepts: { "pattern" => "service_objects" }, judge: judged.outcomes,
      unhosted: [ { section: "pattern", concept: "service_objects", planned_as: "retention" } ]
    )
  end

  it "gives a fixed kind two retries and then drops it like any other" do
    verdicts["code_review"] = [ reject ]

    judged = run

    expect(retry_calls.map { |call| call[1] }).to eq(%w[code_review code_review])
    expect(judged.dropped_sections).to eq([ "code_review" ])
    expect(judged.problem_set).not_to have_key("code_review")
    expect(judged.outcomes["code_review"]).to include(dropped: true, fallback: nil, retries: 2,
                                                      retry_principle: %w[scope_mismatch scope_mismatch])
  end

  it "raises rather than write an empty day when every section is dropped" do
    kinds.each { |kind| verdicts[kind.key] = [ reject ] }
    allow(Rails.logger).to receive(:warn)

    expect { run }.to raise_error(ProviderError::AllSectionsRejectedError)
    expect(finished).to be_empty
    expect(Rails.logger).to have_received(:warn).with(/\[judge_all_rejected\] user=42/)
  end

  describe "a planned section ingest refused as unusable" do
    let(:unusable) { [ ProblemSetIngest::Unusable.new(key: "challenge", concept: "memoization", reason: "bad") ] }

    before do
      drafted.delete("challenge")
      draft.unusable_sections = unusable
    end

    it "is retried with its drafted concept, like a rejection, and ships when the retry is kept" do
      retried_sections["challenge"] = { "concept" => "memoization", "question" => "Retried" }

      judged = run

      expect(retry_calls).to eq([ [ draft, "challenge", "memoization" ] ])
      expect(judged.problem_set["challenge"]).to include("question" => "Retried")
      expect(judged.outcomes["challenge"]).to include(unusable: true, status: :keep, retries: 1, dropped: false)
    end

    it "is dropped once its retries are rejected, and named with its concept" do
      retried_sections["challenge"] = { "concept" => "memoization", "question" => "Retried" }
      verdicts["challenge"] = [ reject ]

      judged = run

      expect(judged.dropped_sections).to eq([ "challenge" ])
      expect(finished.sole.last[:dropped_concepts]).to include("challenge" => "memoization")
    end

    it "is dropped without a retry when it carried no usable concept" do
      draft.unusable_sections = [ ProblemSetIngest::Unusable.new(key: "challenge", concept: nil, reason: "bad") ]

      judged = run

      expect(retry_calls).to be_empty
      expect(judged.dropped_sections).to eq([ "challenge" ])
    end

    it "ignores an unusable section the day never planned" do
      draft.unusable_sections = [ ProblemSetIngest::Unusable.new(key: "plan_review", concept: "scope_creep", reason: "bad") ]
      drafted["challenge"] = { "concept" => "memoization", "question" => "Implement it" }

      expect(run.outcomes).not_to have_key("plan_review")
    end
  end

  it "drops a section whose retry the deadline stopped and lands the kept ones" do
    verdicts["pattern"] = [ reject, { "status" => "keep" } ]
    retried_sections["pattern"] = ProviderError::DeadlineError.new("retry_section")

    judged = run

    expect(judged.problem_set.keys).to eq(%w[code_review challenge])
    expect(judged.dropped_sections).to eq(%w[pattern])
  end

  it "drops without a retry call when the drafted concept is other" do
    drafted["challenge"]["concept"] = "other"
    verdicts["challenge"] = [ reject ]

    judged = run

    expect(retry_calls).to be_empty
    expect(judged.dropped_sections).to eq([ "challenge" ])
    expect(finished.sole.last[:unhosted]).to eq([])
  end

  it "drops a section whose retry fails, logging it instead of raising" do
    verdicts["challenge"] = [ reject ]
    retried_sections["challenge"] = ProviderError::RateLimitError.new("slow down")
    allow(Rails.logger).to receive(:warn)

    judged = run

    expect(judged.dropped_sections).to eq([ "challenge" ])
    expect(judged.outcomes["challenge"]).to include(retries: 0, dropped: true)
    expect(Rails.logger).to have_received(:warn).with(/\[judge_retry_failed\] user=42 section=challenge/)
  end

  [ ProviderError::CredentialChangedError, ProviderError::CredentialCheckError ].each do |failure|
    it "cancels the set on #{failure.name} before the judge runs" do
      verdicts["pattern"] = [ failure.new(previous_attempt: false) ]

      expect { run }.to raise_error(failure)
      expect(finished).to be_empty
      expect(retry_calls).to be_empty
    end

    it "cancels the set on #{failure.name} before regenerating a rejected section" do
      verdicts["challenge"] = [ reject ]
      retried_sections["challenge"] = failure.new(previous_attempt: false)

      expect { run }.to raise_error(failure)
      expect(finished).to be_empty
    end
  end

  describe "the cause each retry is handed" do
    let(:daily_kinds) { [ ExerciseSection::Pattern, ExerciseSection::CodeReview ] }

    def refused(code) = ProviderError::UnusableSectionError.new("No usable section left", code: code)

    before { allow(Rails.logger).to receive(:warn) }

    it "hands the first retry the judge's principle, and the next one the principle that turned down the retry" do
      verdicts["pattern"] = [ reject("scope_mismatch"), reject("underdetermined"), { "status" => "keep" } ]

      run

      expect(retry_causes).to eq(%w[scope_mismatch underdetermined])
    end

    it "hands the next retry the code of a retry ingest refused" do
      verdicts["pattern"] = [ reject("scope_mismatch"), { "status" => "keep" } ]
      retried_sections["pattern"] = [ refused("code_review.snippet_too_long"), drafted["pattern"].merge("question" => "Retried") ]

      run

      expect(retry_causes).to eq(%w[scope_mismatch code_review.snippet_too_long])
    end

    it "hands a retry of a section the draft refused that refusal's code, or nothing when none was recorded" do
      retried_sections["challenge"] = drafted.delete("challenge").merge("question" => "Retried")
      draft.unusable_sections = [ ProblemSetIngest::Unusable.new(key: "challenge", concept: "memoization", reason: "bad",
                                                                   code: "code_review.snippet_missing") ]
      run
      draft.unusable_sections = [ ProblemSetIngest::Unusable.new(key: "challenge", concept: "memoization", reason: "bad") ]
      run

      expect(retry_causes).to eq([ "code_review.snippet_missing", nil ])
    end

    it "hands a retry the failed check a refusal names, from the draft or from a refused retry" do
      key_invalid = "code_review.pr_review_key_invalid"
      verdicts["pattern"] = [ reject("scope_mismatch"), { "status" => "keep" } ]
      retried_sections["pattern"] = [ ProviderError::UnusableSectionError.new("No usable section left", code: key_invalid, failure: "reason_unusable"),
                                      drafted["pattern"].merge("question" => "Retried") ]
      retried_sections["challenge"] = drafted.delete("challenge").merge("question" => "Retried")
      draft.unusable_sections = [ ProblemSetIngest::Unusable.new(key: "challenge", concept: "memoization", reason: "bad", code: key_invalid,
                                                                   failure: "evidence_quote_unresolved") ]

      run

      expect(retry_causes).to contain_exactly("scope_mismatch", "#{key_invalid}.reason_unusable", "#{key_invalid}.evidence_quote_unresolved")
    end
  end

  describe "a retry ingest refused as unusable" do
    def refused = ProviderError::UnusableSectionError.new("No usable section left: Code review snippet runs 52 lines, past 40")

    before { allow(Rails.logger).to receive(:warn) }

    it "spends one retry, logs the refusal, and drops a kind with no retry left" do
      verdicts["challenge"] = [ reject ]
      retried_sections["challenge"] = refused

      judged = run

      expect(retry_calls.size).to eq(1)
      expect(judged.dropped_sections).to eq([ "challenge" ])
      expect(judged.outcomes["challenge"]).to include(retries: 0, unusable_retries: 1, dropped: true, retry_principle: [])
      expect(Rails.logger).to have_received(:warn).with(/\[judge_retry_unusable\] user=42 section=challenge: No usable section left/)
    end

    context "when the kind is one of the plan's daily kinds" do
      let(:daily_kinds) { [ ExerciseSection::Pattern, ExerciseSection::CodeReview ] }

      it "tries again with the retry it has left, and ships a kept one" do
        verdicts["pattern"] = [ reject, { "status" => "keep" } ]
        retried_sections["pattern"] = [ refused, drafted["pattern"].merge("question" => "Retried") ]

        judged = run

        expect(retry_calls.map { |call| call[1..] }).to eq([ %w[pattern service_objects] ] * 2)
        expect(judged.problem_set["pattern"]).to include("question" => "Retried")
        expect(judged.outcomes["pattern"]).to include(status: :keep, retries: 1, unusable_retries: 1, dropped: false,
                                                      retry_principle: [ nil ])
      end

      it "still drops at once when the retry's reply ingest turned down for another reason, such as a wrong concept" do
        verdicts["pattern"] = [ reject ]
        retried_sections["pattern"] = [ ProviderError::InvalidResponseError.new("Retry for pattern returned concept \"x\", not \"service_objects\""),
                                        drafted["pattern"] ]

        judged = run

        expect(retry_calls.size).to eq(1)
        expect(judged.outcomes["pattern"]).to include(retries: 0, dropped: true)
        expect(judged.outcomes["pattern"]).not_to have_key(:unusable_retries)
      end

      it "still drops at once when a retry fails for a provider reason" do
        verdicts["pattern"] = [ reject ]
        retried_sections["pattern"] = [ ProviderError::RateLimitError.new("slow down"), drafted["pattern"] ]

        judged = run

        expect(retry_calls.size).to eq(1)
        expect(judged.outcomes["pattern"]).to include(retries: 0, dropped: true)
        expect(judged.outcomes["pattern"]).not_to have_key(:unusable_retries)
      end
    end
  end

  it "keeps the draft and records the reason when the judge cannot answer" do
    verdicts["code_review"] = [ ProviderError::TimeoutError.new("slow") ]
    verdicts["pattern"]     = [ JudgeVerdict::Invalid.new("bad") ]
    verdicts["challenge"]   = [ ProviderError::RateLimitError.new("busy") ]
    allow(Rails.logger).to receive(:warn)

    judged = run

    expect(judged.problem_set.slice("code_review", "pattern", "challenge")).to eq(drafted.except("architecture"))
    expect(judged.outcomes.transform_values { |outcome| outcome[:fallback] })
      .to eq("code_review" => "timeout", "pattern" => "invalid_output", "challenge" => "rate_limit")
    expect(Rails.logger).to have_received(:warn).with(/\[judge_fallback\]/).exactly(3).times
  end

  describe "a Guided single-file Code Review section the judge cannot answer" do
    before do
      drafted["code_review"] = drafted["code_review"].merge("support_mode" => "guided")
      allow(Rails.logger).to receive(:warn)
    end

    it "drops the section rather than ship it unjudged" do
      verdicts["code_review"] = [ ProviderError::TimeoutError.new("slow") ]

      judged = run

      expect(judged.problem_set).not_to have_key("code_review")
      expect(judged.dropped_sections).to eq(%w[code_review])
      expect(judged.outcomes["code_review"]).to include(dropped: true, fallback: "timeout")
    end

    it "drops a retry whose re-judge fails" do
      verdicts["code_review"] = [ reject, JudgeVerdict::Invalid.new("bad") ]

      judged = run

      expect(judged.problem_set).not_to have_key("code_review")
      expect(judged.outcomes["code_review"]).to include(dropped: true, fallback: "invalid_output", retries: 1)
    end
  end

  describe "a bug_hunt section the judge cannot answer" do
    before do
      drafted["code_review"] = drafted["code_review"].merge("purpose" => "Return the cached total.")
      allow(Rails.logger).to receive(:warn)
    end

    it "drops the section rather than ship it unjudged" do
      verdicts["code_review"] = [ ProviderError::TimeoutError.new("slow") ]

      judged = run

      expect(judged.problem_set).not_to have_key("code_review")
      expect(judged.dropped_sections).to eq(%w[code_review])
      expect(judged.outcomes["code_review"]).to include(dropped: true, fallback: "timeout")
    end

    it "drops a retry whose re-judge fails" do
      verdicts["code_review"] = [ reject, JudgeVerdict::Invalid.new("bad") ]

      judged = run

      expect(judged.problem_set).not_to have_key("code_review")
      expect(judged.outcomes["code_review"]).to include(dropped: true, fallback: "invalid_output", retries: 1)
    end
  end

  it "records a truncated judge reply under the reason the review judge uses" do
    verdicts["code_review"] = [ ProviderError::TruncatedResponseError.new("cut off") ]
    allow(Rails.logger).to receive(:warn)

    expect(run.outcomes["code_review"][:fallback]).to eq("truncated")
  end

  it "asks the factory for a fresh provider for every judge and retry call" do
    verdicts["pattern"] = [ reject, { "status" => "keep" } ]
    built = 0
    counting = -> { built += 1; providers.call }

    described_class.call(user: user, draft: draft, providers: counting, finish: finish)

    expect(built).to eq(kinds.size + 2)
  end

  it "retries a rejected retry no further when the kind allows one" do
    verdicts["pattern"] = [ reject, reject ]

    run

    expect(retry_calls.size).to eq(1)
  end

  context "when the kind is one of the plan's daily kinds" do
    let(:daily_kinds) { [ ExerciseSection::Pattern, ExerciseSection::CodeReview ] }

    it "gives it as many retries as the plan allows a daily kind" do
      verdicts["pattern"] = [ reject, reject("underdetermined"), { "status" => "keep" } ]

      judged = run

      expect(retry_calls.map { |call| call[1] }).to eq(%w[pattern pattern])
      expect(judged.outcomes["pattern"]).to include(status: :keep, retries: 2, dropped: false)
      # One entry per judged retry, so the rejected first attempt never describes the section that shipped.
      expect(judged.outcomes["pattern"]).to include(retry_principle: [ "underdetermined", nil ],
                                                    retry_evidence: [ "quoted", nil ], retry_reason: [ "because", nil ])
    end

    it "drops a section once every retry its kind allows is rejected" do
      verdicts["pattern"] = [ reject, reject, reject("underdetermined") ]

      judged = run

      expect(retry_calls.size).to eq(2)
      expect(judged.outcomes["pattern"]).to include(retries: 2, dropped: true, retry_principle: %w[scope_mismatch underdetermined])
    end
  end

  # The diagnostics log serializes these hashes, so key order is part of the log line.
  describe "the cause a Debugging rejection hands its retry" do
    let(:kinds) { [ ExerciseSection::Pattern, ExerciseSection::Debugging ] }
    let(:daily_kinds) { kinds }
    let(:drafted) { super().merge("debugging" => { "concept" => ConceptVocabulary::DEBUGGING_CONCEPTS.first, "title" => "Charged twice" }) }

    def defect(name) = { "status" => "reject", "defect" => name, "evidence" => "the symptom", "reason" => "It shows the defect." }

    before do
      allow(Rails.logger).to receive(:warn)
      draft.kind_rungs = draft.kind_rungs.merge("debugging" => "senior")
    end

    it "hands each retry its defect's own line, while the other kinds still pass their principle" do
      verdicts["debugging"] = [ defect("stage_one_leaks_cause"), defect("unsolvable"), { "status" => "keep", "reason" => "Fine." } ]
      verdicts["pattern"] = [ reject("scope_mismatch"), { "status" => "keep" } ]

      run

      expect(retry_causes).to contain_exactly("debugging.stage_one_leaks_cause", "debugging.unsolvable", "scope_mismatch")
      expect(retry_causes.select { |cause| cause.start_with?("debugging.") }).to eq(%w[debugging.stage_one_leaks_cause debugging.unsolvable])
    end

    it "records the principle in the outcome the log writes, never the defect" do
      verdicts["debugging"] = [ defect("stage_one_leaks_cause"), defect("unsolvable"), defect("underdetermined") ]

      judged = run

      expect(judged.dropped_sections).to eq([ "debugging" ])
      expect(judged.outcomes["debugging"]).to include(principle: "reasoning_failure", retry_principle: %w[underdetermined underdetermined])
      expect(judged.outcomes["debugging"].to_s).not_to include("debugging.")
      expect(finished.last.last[:judge]["debugging"]).to eq(judged.outcomes["debugging"])
    end
  end

  describe "the outcome a rejection leaves" do
    def outcome_for(*pattern_verdicts)
      verdicts["pattern"] = pattern_verdicts
      run.outcomes["pattern"]
    end

    it "lists a dropped section's fields in the order the log has always written them" do
      outcome = outcome_for(reject, reject("underdetermined"))

      expect(outcome.keys).to eq(%i[status issues principle retries dropped fallback latency_ms evidence reason
                                    retry_principle retry_issues retry_evidence retry_reason])
      expect(outcome.except(:latency_ms)).to eq(
        status: :reject, issues: [], principle: "scope_mismatch", retries: 1, dropped: true, fallback: nil,
        evidence: "quoted", reason: "because", retry_principle: [ "underdetermined" ], retry_issues: [ [] ],
        retry_evidence: [ "quoted" ], retry_reason: [ "because" ]
      )
    end

    it "lists a kept retry's fields in the same order" do
      outcome = outcome_for(reject, { "status" => "keep" })

      expect(outcome.keys).to eq(%i[status issues principle retries dropped fallback latency_ms evidence reason
                                    retry_principle retry_issues retry_evidence retry_reason])
      expect(outcome.except(:latency_ms)).to eq(
        status: :keep, issues: [], principle: "scope_mismatch", retries: 1, dropped: false, fallback: nil,
        evidence: "quoted", reason: "because", retry_principle: [ nil ], retry_issues: [ [] ],
        retry_evidence: [ nil ], retry_reason: [ nil ]
      )
    end

    it "lists a re-judge fallback's fields in the same order" do
      allow(Rails.logger).to receive(:warn)
      outcome = outcome_for(reject, ProviderError::TimeoutError.new("slow"))

      expect(outcome.keys).to eq(%i[status issues principle retries dropped fallback latency_ms evidence reason
                                    retry_principle retry_issues retry_evidence retry_reason])
      expect(outcome.except(:latency_ms)).to eq(
        status: :keep, issues: [], principle: "scope_mismatch", retries: 1, dropped: false, fallback: "timeout",
        evidence: "quoted", reason: "because", retry_principle: [ nil ], retry_issues: [ [] ],
        retry_evidence: [ nil ], retry_reason: [ nil ]
      )
    end

    it "drops a retry whose re-judge the deadline stopped, and starts no further retry" do
      allow(Rails.logger).to receive(:warn)
      outcome = outcome_for(reject, ProviderError::DeadlineError.new("judge_section"))

      expect(retry_calls.size).to eq(1)
      expect(outcome.keys).to eq(%i[status issues principle retries dropped fallback latency_ms evidence reason
                                    retry_principle retry_issues retry_evidence retry_reason])
      expect(outcome.except(:latency_ms)).to eq(
        status: :reject, issues: [], principle: "scope_mismatch", retries: 1, dropped: true, fallback: "deadline",
        evidence: "quoted", reason: "because", retry_principle: [ nil ], retry_issues: [ [] ],
        retry_evidence: [ nil ], retry_reason: [ nil ]
      )
    end

    it "lists a failed retry's fields in the same order" do
      allow(Rails.logger).to receive(:warn)
      retried_sections["pattern"] = ProviderError::RateLimitError.new("slow down")
      outcome = outcome_for(reject)

      expect(outcome.keys).to eq(%i[status issues principle retries dropped fallback latency_ms evidence reason
                                    retry_principle retry_issues retry_evidence retry_reason])
      expect(outcome.except(:latency_ms)).to eq(
        status: :reject, issues: [], principle: "scope_mismatch", retries: 0, dropped: true, fallback: nil,
        evidence: "quoted", reason: "because", retry_principle: [], retry_issues: [],
        retry_evidence: [], retry_reason: []
      )
    end
  end

  it "keeps a code review's planted key unchanged through a prose edit" do
    key = FakeService::EXERCISE_PROBLEM_SET.dig("code_review", "answer_key")
    drafted["code_review"] = drafted["code_review"].merge("answer_key" => key)
    verdicts["code_review"] = [ { "status" => "edit", "issues" => [ { "type" => "padding", "evidence" => "x" } ],
                                  "fields" => { "question" => "Edited question?" } } ]

    judged = run

    expect(judged.problem_set["code_review"]).to include("question" => "Edited question?", "answer_key" => key)
  end

  it "leaves the draft's own problem set untouched" do
    verdicts["pattern"] = [ reject, reject ]

    expect { run }.not_to change { drafted.deep_dup }
  end

  describe "a section the judge solves blind" do
    let(:kinds) { [ ExerciseSection::CodeReview, ExerciseSection::DesignComparison ] }
    let(:drafted) do
      {
        "code_review" => { "concept" => "n_plus_one", "question" => "What is wrong?", "snippet" => "code" },
        "design_comparison" => { "concept" => "open_closed", "question" => "Which fits?", "piece_a" => "a", "piece_b" => "b",
                                 "answer_key" => { "better" => "b", "deciding_fact" => "SECRET fact",
                                                   "principle" => "SECRET principle", "why_other_fails" => "SECRET cost" } }
      }
    end
    let(:logged) { [] }

    before { allow(Rails.logger).to receive(:warn) { |message| logged << message } }

    def solve(status, better)
      { "status" => status, "better" => better }
    end

    context "with descriptive demand evidence" do
      let(:demand) { { "status" => "matches", "artifact_quote" => "new pricing policy", "reason" => "The task requires connecting the stated change constraint to the extension boundary." } }

      before do
        drafted["design_comparison"].merge!("scenario" => "Each customer supplies a new pricing policy every month. Orders currently use the shown discount policy.",
          "piece_a" => "module Pricing\n  def self.calculate(order) = order.total * 0.9\nend\ndef price(order) = Pricing.calculate(order)", "piece_b" => "class DiscountPolicy\n  def price(order) = order.total * 0.9\nend\ndef price(order) = order.policy.price(order)")
      end

      it "captures only a corroborated kept A/B task without changing the solve receipt or call count" do
        verdicts["design_comparison"] = [ solve("keep", "b").merge("demand" => demand) ]
        result = run
        saved = result.plan_notes.dig("demand_judgments", "design_comparison")
        expect(saved).to include("mode" => "design_comparison", "version" => 2)
        expect(DemandJudgment.verified(saved, kind: ExerciseSection::DesignComparison, section: result.problem_set.fetch("design_comparison"), rung: "senior", notes: result.plan_notes)).to eq(saved)
        expect(result.outcomes.fetch("design_comparison")).to include(status: :keep, solve_matched: [ true ])
        expect(result.solves.sole).to have_attributes(matched: true, shipped: true)
        expect(judged_calls.size).to eq(kinds.size)
        expect(result.problem_set.to_json).not_to include("artifact_digest", "demand_judgments")
      end

      [ "senior", "principal_engineer" ].each do |rung|
        it "preserves ordinary #{rung} mismatch acceptance without an observation" do
          draft.kind_rungs["design_comparison"] = rung
          verdicts["design_comparison"] = [ solve("keep", "a").merge("demand" => demand) ]
          result = run
          expect(result.outcomes.fetch("design_comparison")).to include(status: :keep, solve_matched: [ false ], retries: 0)
          expect(result.plan_notes.fetch("demand_judgments", {})).not_to have_key("design_comparison")
          expect(result.solves.sole).to have_attributes(matched: false, shipped: true)
          expect(judged_calls.size).to eq(kinds.size)
        end
      end

      it "keeps the ordinary missing-solve fallback without an observation" do
        verdicts["design_comparison"] = [ { "status" => "keep", "demand" => demand } ]
        result = run
        expect(result.outcomes.fetch("design_comparison")).to include(fallback: "invalid_output")
        expect(result.plan_notes.fetch("demand_judgments", {})).not_to have_key("design_comparison")
      end

      it "binds a replacement observation after rejection and preserves the blind solve chain" do
        original = drafted.fetch("design_comparison").deep_dup
        replacement = original.merge("scenario" => "Each customer supplies a different tax policy every week.")
        verdicts["design_comparison"] = [ solve("reject", "b").merge("principle" => "underdetermined", "evidence" => "stated constraint", "reason" => "Missing facts", "demand" => demand),
          solve("keep", "b").merge("demand" => demand.merge("artifact_quote" => "different tax policy")) ]
        retried_sections["design_comparison"] = replacement
        result = run
        saved = result.plan_notes.dig("demand_judgments", "design_comparison")
        expect(saved).to include("artifact_quote" => "different tax policy")
        expect(DemandJudgment.verified(saved, kind: ExerciseSection::DesignComparison, section: original, rung: "senior", notes: result.plan_notes)).to be_nil
        expect(result.solves.map { |receipt| [ receipt.attempt, receipt.shipped, receipt.never_shown_reason ] }).to eq([ [ 0, false, "replaced_by_retry" ], [ 1, true, nil ] ])
        expect(judged_calls.size).to eq(kinds.size + 1)
      end

      it "keeps the ordinary provider fallback without a capture" do
        verdicts["design_comparison"] = [ ProviderError::TimeoutError.new("slow") ]
        result = run
        expect(result.outcomes.fetch("design_comparison")).to include(status: :keep, fallback: "timeout")
        expect(result.plan_notes.fetch("demand_judgments", {})).not_to have_key("design_comparison")
        expect(result.solves.sole).to have_attributes(shipped: true, unsolved_reason: "timeout")
      end

      [ "b", "a" ].each do |recheck_solve|
        it "omits evidence after an edit recheck solving #{recheck_solve}, including restored originals" do
          verdicts["design_comparison"] = [ { "status" => "edit", "better" => "b", "issues" => [ { "type" => "padding", "evidence" => "question" } ],
            "fields" => { "question" => "Which design fits the stated changing policy requirement?" }, "demand" => demand },
            solve("keep", recheck_solve).merge("demand" => demand) ]
          result = run
          expect(result.plan_notes.fetch("demand_judgments", {})).not_to have_key("design_comparison")
          expect(result.plan_notes.fetch("demand_modes", {})).not_to have_key("design_comparison")
          expect(result.outcomes.fetch("design_comparison")).to include(status: :edit, edit_reverted: recheck_solve == "a")
          expect(result.solves.size).to eq(2)
          expect(judged_calls.size).to eq(kinds.size + 1)
        end
      end
    end

    it "records an agreeing solve without logging a mismatch" do
      verdicts["design_comparison"] = [ solve("keep", "b") ]

      expect(run.outcomes["design_comparison"]).to include(solve_matched: [ true ], status: :keep)
      expect(logged.grep(/judge_solve_mismatch/)).to be_empty
    end

    # JudgeVerdict never quotes the solve (judge_verdict_spec), while a provider error's body can echo the section.
    it "logs a refused verdict's message, and only the reason code for any other judge failure" do
      verdicts["design_comparison"] = [ JudgeVerdict::Invalid.new('unknown status "maybe"') ]
      verdicts["code_review"] = [ ProviderError::TimeoutError.new("SECRET body echo") ]

      judged = run

      expect(judged.outcomes["design_comparison"]).to include(fallback: "invalid_output")
      expect(logged.grep(/judge_fallback/)).to contain_exactly(
        '[judge_fallback] user=42 section=design_comparison reason=invalid_output: unknown status "maybe"',
        "[judge_fallback] user=42 section=code_review reason=timeout"
      )
    end

    it "logs a cut-off judge reply's message, which names only its output-token count" do
      verdicts["design_comparison"] = [ solve("keep", "b") ]
      verdicts["code_review"] = [ ProviderError::TruncatedResponseError.new("Provider did not finish its reply (2048 output tokens, thinking included)") ]

      judged = run

      expect(judged.outcomes["code_review"]).to include(fallback: "truncated")
      expect(logged.grep(/judge_fallback/)).to contain_exactly(
        "[judge_fallback] user=42 section=code_review reason=truncated: Provider did not finish its reply (2048 output tokens, thinking included)"
      )
    end

    it "logs a mismatch with the rung only, and lets the verdict stand while rejection is off" do
      verdicts["design_comparison"] = [ solve("keep", "a") ]

      judged = run

      expect(judged.outcomes["design_comparison"]).to include(solve_matched: [ false ], status: :keep)
      expect(judged.problem_set).to have_key("design_comparison")
      line = logged.grep(/judge_solve_mismatch/).sole
      expect(line).to eq("[judge_solve_mismatch] user=42 section=design_comparison rung=senior")
      expect(described_class::REJECT_SOLVE_MISMATCH_BELOW_PRINCIPAL).to be(false)
    end

    it "rejects a mismatch as underdetermined below principal once the switch is on" do
      stub_const("#{described_class}::REJECT_SOLVE_MISMATCH_BELOW_PRINCIPAL", true)
      verdicts["design_comparison"] = [ solve("keep", "a"), solve("keep", "b") ]

      judged = run

      expect(judged.outcomes["design_comparison"]).to include(principle: "underdetermined", retries: 1, status: :keep,
                                                              solve_matched: [ false, true ])
    end

    it "never rejects a mismatch at principal_engineer, switch or not" do
      stub_const("#{described_class}::REJECT_SOLVE_MISMATCH_BELOW_PRINCIPAL", true)
      draft.difficulty = KindDifficulty.new(levels: { "design_comparison" => "principal_engineer" }, locked: [])
      draft.kind_rungs = draft.difficulty.rungs(skill_level: user.skill_level)
      verdicts["design_comparison"] = [ solve("keep", "a") ]

      expect(run.outcomes["design_comparison"]).to include(status: :keep, retries: 0)
    end

    it "keeps the judge's evidence and reason, and the key, out of the outcome" do
      verdicts["design_comparison"] = [ solve("reject", "a").merge("principle" => "reasoning_failure",
                                                                    "evidence" => "SECRET quote", "reason" => "SECRET why"),
                                        solve("keep", "b") ]

      outcome = run.outcomes["design_comparison"]

      expect(outcome).not_to include(:evidence, :reason, :retry_evidence, :retry_reason)
      expect(outcome.to_s).not_to include("SECRET", "better")
      expect(logged.join).not_to include("SECRET")
    end

    describe "an edit, judged once more" do
      def edit_verdict(better: "b")
        solve("edit", better).merge("issues" => [ { "type" => "padding", "evidence" => "x" } ],
                                    "fields" => { "question" => "Edited question?" })
      end

      it "ships the edit when the second judgment keeps it and solves it to the key" do
        verdicts["design_comparison"] = [ edit_verdict, solve("keep", "b") ]

        judged = run

        expect(judged.problem_set["design_comparison"]["question"]).to eq("Edited question?")
        expect(judged.outcomes["design_comparison"]).to include(status: :edit, edit_reverted: false, solve_matched: [ true, true ])
        expect(judged_calls.count { |call| call[1] == "design_comparison" }).to eq(2)
      end

      it "ships the unedited draft when the second judgment rejects the edit" do
        verdicts["design_comparison"] = [ edit_verdict, solve("reject", "b").merge("principle" => "underdetermined",
                                                                                   "evidence" => "x", "reason" => "r") ]

        judged = run

        expect(judged.problem_set["design_comparison"]["question"]).to eq("Which fits?")
        expect(judged.outcomes["design_comparison"]).to include(edit_reverted: true, dropped: false)
      end

      it "ships the unedited draft when the edited section's solve mismatches the key" do
        verdicts["design_comparison"] = [ edit_verdict, solve("keep", "a") ]

        expect(run.outcomes["design_comparison"]).to include(edit_reverted: true, solve_matched: [ true, false ])
      end

      it "ships the unedited draft when the second judgment cannot answer" do
        verdicts["design_comparison"] = [ edit_verdict, ProviderError::TimeoutError.new("slow") ]

        judged = run

        expect(judged.problem_set["design_comparison"]["question"]).to eq("Which fits?")
        expect(judged.outcomes["design_comparison"]).to include(edit_reverted: true, solve_matched: [ true ])
      end

      it "makes no second call for a kind whose edits are not re-judged" do
        verdicts["code_review"] = [ { "status" => "edit", "issues" => [ { "type" => "padding", "evidence" => "x" } ],
                                      "fields" => { "question" => "Edited" } } ]

        judged = run

        expect(judged_calls.count { |call| call[1] == "code_review" }).to eq(1)
        expect(judged.outcomes["code_review"]).not_to have_key(:edit_reverted)
      end
    end

    describe "the solves it hands back" do
      let(:comparison) { drafted["design_comparison"] }

      def edit_of(better)
        solve("edit", better).merge("issues" => [ { "type" => "padding", "evidence" => "x" } ], "fields" => { "question" => "Edited question?" })
      end

      def rejection(better = "b")
        solve("reject", better).merge("principle" => "underdetermined", "evidence" => "x", "reason" => "r")
      end

      def visibility(solves) = solves.map { |each| [ each.attempt, each.edit_check, each.shipped, each.never_shown_reason ] }

      it "answers every field JudgeSolve.record! reads" do
        expect(JudgedGeneration::Solve.members).to include(*JudgeSolve::SOLVE_FIELDS)
      end

      it "records a matched draft that shipped as one shipped solve, with the section as judged and its key" do
        verdicts["design_comparison"] = [ solve("keep", "b") ]

        judged = run

        expect(judged.solves.sole).to have_attributes(
          section: "design_comparison", attempt: 0, edit_check: false, rung: "senior", locked: false, concept: "open_closed",
          judged_section: comparison, judge_status: "keep", judge_pick: "b", key_better: "b", matched: true,
          unsolved_reason: nil, unsolved_detail: nil, edit_reverted: false, revert_reason: nil,
          judge_provider: "anthropic", judge_model: "judge-model", shipped: true, never_shown_reason: nil
        )
        expect(judged.solves.sole.judged_section).to include("answer_key" => include("better" => "b"))
      end

      it "records a mismatched draft that shipped as shipped and unmatched" do
        verdicts["design_comparison"] = [ solve("keep", "a") ]

        expect(run.solves.sole).to have_attributes(judge_pick: "a", matched: false, shipped: true, never_shown_reason: nil)
      end

      it "records no solve for a kind the judge does not solve" do
        verdicts["code_review"] = [ reject ]

        expect(run.solves.map(&:section)).to all(eq("design_comparison"))
      end

      it "ships the edit check of a kept edit, and gives the pre-edit draft no reason since its key shipped" do
        verdicts["design_comparison"] = [ edit_of("b"), solve("keep", "b") ]

        solves = run.solves

        expect(visibility(solves)).to eq([ [ 0, false, false, nil ], [ 0, true, true, nil ] ])
        expect(solves.last).to have_attributes(edit_reverted: false, revert_reason: nil)
        expect(solves.last.judged_section).to include("question" => "Edited question?", "answer_key" => comparison["answer_key"])
        expect(solves.first.judged_section).to eq(comparison)
      end

      {
        "solve_mismatch" => -> { solve("keep", "a") },
        "judge_rejected" => -> { rejection },
        "judge_failed"   => -> { ProviderError::TimeoutError.new("slow") }
      }.each do |reason, check|
        it "ships the pre-edit draft of an edit reverted for #{reason}, and records the edit check unshipped with no reason" do
          verdicts["design_comparison"] = [ edit_of("b"), instance_exec(&check) ]

          solves = run.solves

          expect(visibility(solves)).to eq([ [ 0, false, true, nil ], [ 0, true, false, nil ] ])
          expect(solves.last).to have_attributes(edit_reverted: true, revert_reason: reason)
          expect(solves.last.judged_section["question"]).to eq("Edited question?")
        end
      end

      it "records a judge that failed on the edit check with no pick" do
        verdicts["design_comparison"] = [ edit_of("b"), ProviderError::TimeoutError.new("slow") ]

        expect(run.solves.last).to have_attributes(judge_status: nil, judge_pick: nil, matched: nil, unsolved_reason: "timeout")
      end

      it "marks a rejected draft replaced by the retry that shipped" do
        verdicts["design_comparison"] = [ rejection, solve("keep", "b") ]

        solves = run.solves

        expect(visibility(solves)).to eq([ [ 0, false, false, "replaced_by_retry" ], [ 1, false, true, nil ] ])
        expect(solves.last.judged_section["question"]).to eq("Retried")
      end

      it "attributes each attempt to its draft and the judge that returned that pass" do
        draft.draft_model = "draft-snapshot"
        verdicts["design_comparison"] = [ rejection, edit_of("b"), solve("keep", "b") ]
        retried_sections["design_comparison"] = JudgedGeneration::Retry.new(
          section: comparison.merge("question" => "Retried"), draft_model: "retry-snapshot")
        default_providers = providers
        models = %w[judge-draft judge-retry judge-edit]
        routed_providers = lambda do
          worker = default_providers.call
          judge_model = "requested-judge"
          worker.with(judge_section: ->(learner, kind, section, **options) {
            judge_model = models.shift if kind == ExerciseSection::DesignComparison
            worker.judge_section.call(learner, kind, section, **options)
          }, judge_identity: -> { { judge_provider: "anthropic", judge_model: judge_model } })
        end

        judged = described_class.call(user: user, draft: draft, providers: routed_providers, finish: finish)

        expect(judged.solves.map { |pass| [ pass.attempt, pass.edit_check, pass.draft_model, pass.judge_model ] }).to eq([
          [ 0, false, "draft-snapshot", "judge-draft" ],
          [ 1, false, "retry-snapshot", "judge-retry" ],
          [ 1, true, "retry-snapshot", "judge-edit" ]
        ])
      end

      it "marks every attempt of a section whose retries were all rejected as dropped" do
        verdicts["design_comparison"] = [ rejection ]

        judged = run

        expect(judged.dropped_sections).to eq([ "design_comparison" ])
        expect(visibility(judged.solves)).to eq([ [ 0, false, false, "section_dropped" ], [ 1, false, false, "section_dropped" ],
                                                  [ 2, false, false, "section_dropped" ] ])
      end

      it "marks a retry whose re-judge the deadline stopped as dropped, with the draft" do
        verdicts["design_comparison"] = [ rejection, ProviderError::DeadlineError.new("judge_section") ]

        solves = run.solves

        expect(visibility(solves)).to eq([ [ 0, false, false, "section_dropped" ], [ 1, false, false, "section_dropped" ] ])
        expect(solves.last).to have_attributes(unsolved_reason: "deadline", judge_pick: nil)
      end

      it "numbers a judged retry after a refused one as the first retry, so attempts never skip" do
        verdicts["design_comparison"] = [ rejection, solve("keep", "b") ]
        retried_sections["design_comparison"] = [ ProviderError::UnusableSectionError.new("No usable section left"),
                                                  drafted["design_comparison"].merge("question" => "Retried") ]

        expect(visibility(run.solves)).to eq([ [ 0, false, false, "replaced_by_retry" ], [ 1, false, true, nil ] ])
      end

      it "marks the draft dropped when its retry could not be generated" do
        verdicts["design_comparison"] = [ rejection ]
        retried_sections["design_comparison"] = ProviderError::RateLimitError.new("busy")

        expect(visibility(run.solves)).to eq([ [ 0, false, false, "section_dropped" ] ])
      end

      it "ships a draft the judge could not answer, with no pick and the refusal message kept" do
        verdicts["design_comparison"] = [ JudgeVerdict::Invalid.new('unknown status "maybe"') ]

        expect(run.solves.sole).to have_attributes(
          shipped: true, never_shown_reason: nil, judge_status: nil, judge_pick: nil, matched: nil, key_better: "b",
          unsolved_reason: "invalid_output", unsolved_detail: 'unknown status "maybe"'
        )
      end

      it "bounds a refusal message that echoes a long judge-written value, in the solve and in the log" do
        echoed = "x" * (described_class::REFUSAL_DETAIL_LIMIT * 3)
        verdicts["design_comparison"] = [ JudgeVerdict::Invalid.new("unknown status #{echoed.inspect}") ]

        detail = run.solves.sole.unsolved_detail

        expect(detail.length).to eq(described_class::REFUSAL_DETAIL_LIMIT)
        expect(detail).to start_with('unknown status "xxx')
        expect(logged.grep(/judge_fallback/).sole).to eq(
          "[judge_fallback] user=42 section=design_comparison reason=invalid_output: #{detail}"
        )
      end

      it "keeps no detail for a judge failure that is not a refused verdict" do
        verdicts["design_comparison"] = [ ProviderError::TimeoutError.new("SECRET body echo") ]

        expect(run.solves.sole).to have_attributes(shipped: true, unsolved_reason: "timeout", unsolved_detail: nil)
      end

      it "records the rejection the mismatch switch makes as a draft the retry replaced" do
        stub_const("#{described_class}::REJECT_SOLVE_MISMATCH_BELOW_PRINCIPAL", true)
        verdicts["design_comparison"] = [ solve("keep", "a"), solve("keep", "b") ]

        expect(visibility(run.solves)).to eq([ [ 0, false, false, "replaced_by_retry" ], [ 1, false, true, nil ] ])
      end

      it "decides shipped from what the run kept, so a field stamped on the shipped section afterwards changes nothing" do
        verdicts["design_comparison"] = [ edit_of("b"), solve("keep", "b") ]
        unstamped = visibility(run.solves)
        verdicts["design_comparison"] = [ edit_of("b"), solve("keep", "b") ]
        stamping = ->(set, **) { set["design_comparison"]["stamped_after_judging"] = true }

        judged = described_class.call(user: user, draft: draft, providers: providers, finish: stamping)

        expect(judged.problem_set["design_comparison"]).to include("stamped_after_judging" => true)
        expect(visibility(judged.solves)).to eq(unstamped)
        expect(judged.solves.map(&:judged_section)).to all(satisfy { |section| !section.key?("stamped_after_judging") })
      end

      it "keeps the solves out of the outcomes and out of what the finish step is handed" do
        verdicts["design_comparison"] = [ rejection, edit_of("b"), solve("keep", "b") ]

        judged = run

        set, logs = finished.sole
        expect(judged.solves.size).to eq(3)
        expect(logs.keys).to eq(%i[dropped_concepts judge unhosted])
        expect([ judged.outcomes, logs ].to_s).not_to include("SECRET", "judged_section", "judge_pick", "Solve")
        expect(set["design_comparison"]).to eq(judged.problem_set["design_comparison"])
      end

      it "hands a retry the draft, the kind and the concept, never the section the judge rejected" do
        verdicts["design_comparison"] = [ rejection, rejection, solve("keep", "b") ]
        received = []
        retrying = lambda do
          providers.call.with(retry_section: lambda { |retry_draft, kind, concept, _cause|
            received << [ retry_draft, kind, concept ]
            comparison.merge("question" => "Retry #{received.size}", "piece_a" => "REJECTED-RETRY-#{received.size}")
          })
        end

        described_class.call(user: user, draft: draft, providers: retrying, finish: finish)

        expect(received.map(&:first)).to all(equal(draft))
        expect(received.map { |call| call.drop(1) }).to eq([ [ ExerciseSection::DesignComparison, "open_closed" ] ] * 2)
        expect(draft.problem_set).to eq(drafted)
        expect(received.last.inspect).not_to include("REJECTED-RETRY-1")
        expect(received.flatten).to all(satisfy { |arg| !arg.is_a?(Hash) })
      end
    end
  end
end
