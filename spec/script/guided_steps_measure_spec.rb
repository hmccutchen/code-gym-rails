require "rails_helper"
require Rails.root.join("script/guided_steps_measure")

RSpec.describe GuidedStepsMeasure do
  let(:out)      { StringIO.new }
  let(:usage)    { [] }
  let(:recorder) { described_class::Recorder.new }
  let(:kind)     { ExerciseSection::Pattern }
  let(:prompts)  { [] }
  let(:verdicts) { [] }
  let(:drafted)  { [] }
  let(:stops)    { [] }
  let(:concepts) { [] }
  let(:time_out) { nil }
  let(:interrupt) { nil }
  let(:service)  { described_class.service("sk-ant-test", usage, recorder) }

  def measure(count: 2, kinds: [ kind ], with: service, review_type: nil, support: described_class::GUIDED)
    described_class.new(kinds: kinds, language: "ruby_rails", count: count, service: with, recorder: recorder, usage: usage, out: out,
                        review_type: review_type, support: support)
  end

  def reject = { "status" => "reject", "principle" => "reasoning_failure", "evidence" => "e", "reason" => "r" }

  def fixture = FakeService::Pattern::GUIDED

  def tally_of(run) = run.tallies.sole

  # Each draft takes the next change queued in `drafted`, then carries the concept it was asked for; `stops` ends a reply early.
  before do
    seen, queued, changes, timing_out, stopping, asked, interrupting = prompts, verdicts, drafted, time_out, stops, concepts, interrupt
    connection = Faraday.new do |f|
      f.adapter :test do |stub|
        stub.post(ClaudeService::API_URL) do |env|
          body    = JSON.parse(env.body)
          system  = body["system"].is_a?(Array) ? body["system"].first["text"] : body["system"]
          prompt  = body["messages"].last["content"]
          concept = prompt[/concept must be exactly `([^`]+)`/, 1]
          purpose = concept ? "retry_section" : purpose_for(system)
          seen << purpose
          asked << concept if concept
          raise Faraday::TimeoutError, "read timeout" if purpose == timing_out
          raise Interrupt if purpose == interrupting
          text = FakeService.new("unused").send(:call, AiService.request_for(purpose, system: system, prompt: prompt))[:text]
          if concept
            key = JSON.parse(text).keys.find { |candidate| prompt.include?(%("#{candidate}": {)) }
            section = JSON.parse(text).fetch(key).merge("concept" => concept)
            text = { key => (changes.shift || ->(drafted_section) { drafted_section }).call(section) }.to_json
          elsif purpose == "judge_section" && queued.any?
            text = queued.shift.to_json
          end
          stop = stopping.first&.first == purpose ? stopping.shift.last : "end_turn"
          [ 200, {}, { "content" => [ { "type" => "text", "text" => text } ], "stop_reason" => stop,
                       "usage" => { "input_tokens" => 70, "output_tokens" => 30 } }.to_json ]
        end
      end
    end
    allow_any_instance_of(ClaudeService).to receive(:build_connection).and_return(connection)
  end

  it "tallies the parsed draft before running the supplied reader inside the diagnostic boundary" do
    tally = double("tally", call_time: nil)
    recorder.tally = tally
    allow(tally).to receive(:draft)
    logged = []
    allow(Rails.logger).to receive(:warn) { |line| logged << line }
    failure = ProviderError::UnusableSectionError.new("private refusal", code: "pattern.parts_unusable")

    expect {
      service.send(:generate_problem_set, nil, "generate_exercise", "ruby_rails", "prompt", subject: "problem set") do |reply|
        expect(tally).to have_received(:draft).with(reply).once
        expect(reply).to be_a(Hash)
        raise failure
      end
    }.to raise_error { |error| expect(error).to equal(failure) }
    expect(logged.grep(/provider_failure/).size).to eq(1)
    expect(usage.size).to eq(1)
  end

  it "keeps the parsed reply and draft tally for calls without a reader" do
    tally = double("tally", draft: nil, call_time: nil)
    recorder.tally = tally
    reply = service.send(:generate_problem_set, nil, "generate_exercise", "ruby_rails", "prompt", subject: "problem set")

    expect(reply).to be_a(Hash)
    expect(tally).to have_received(:draft).with(reply).once
  end

  it "measures the kinds --kinds names, offered or not" do
    expect(described_class.kinds(%w[architecture])).to eq([ ExerciseSection::Architecture ])
    expect(described_class.kinds(%w[pattern system_design])).to eq([ ExerciseSection::Pattern, ExerciseSection::SystemDesign ])
    expect { described_class.kinds(%w[challenge]) }.to raise_error(ArgumentError, /challenge has no Guided steps to measure/)
  end

  it "counts Code Review's Guided mode as offered through its own Setup choice, apart from its types" do
    expect(described_class.offers_guided?(ExerciseSection::CodeReview)).to be(true)

    allow(ExerciseSection::CodeReview).to receive(:support_variants).and_return([])
    expect(described_class.offers_guided?(ExerciseSection::CodeReview)).to be(false)
  end

  it "refuses to pick a default once every kind with Guided steps offers its Guided variant" do
    expect { described_class.kinds }.to raise_error(ArgumentError, /Every kind with Guided steps already offers it; name kinds with --kinds: code_review, pattern, architecture, system_design/)
  end

  it "reads whether a kind offers its Guided variant from the kind" do
    allow(ExerciseSection::Pattern).to receive_messages(addition_variants: [], standing_variants: [], support_variants: [])

    expect(described_class.kinds).to eq([ ExerciseSection::Pattern ])
  end

  it "pins Code Review to a review type with Guided steps, offered or not, and refuses Bug Hunt or any other kind" do
    %w[test_file multi_file pr_review].each do |type|
      expect(described_class.review_type(type, [ ExerciseSection::CodeReview ])).to eq(type)
    end
    expect { described_class.review_type("bug_hunt", [ ExerciseSection::CodeReview ]) }
      .to raise_error(ArgumentError, /bug_hunt has no Guided steps to measure: application_code, test_file, schema_review, multi_file, pr_review/)
    expect { described_class.review_type("test_file", [ ExerciseSection::Pattern ]) }.to raise_error(ArgumentError, /--review-type needs code_review alone/)
    expect(described_class.review_type(nil, [ ExerciseSection::Pattern ])).to be_nil
  end

  it "drafts every pinned Code Review section as that type on one file, through the Add route, stamped Guided" do
    plans = []
    allow(ExerciseDraft).to receive(:retry_section).and_wrap_original do |original, draft, *args, **options|
      plans << draft.plan
      original.call(draft, *args, **options)
    end
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    run = measure(count: 2, kinds: [ ExerciseSection::CodeReview ], review_type: "test_file")
    run.call("ignored")

    expect(plans.map { |plan| [ plan.code_review_mode, plan.code_review_files, plan.variant_resolved ] }.uniq).to eq([ [ :test_file, :single, true ] ])
    expect(plans).to all(satisfy { |plan| ExerciseSection::CodeReview.stepped_format?(plan) })
    sections = kept.last["sections"]
    expect(sections.map { |entry| entry["outcome"] }).to eq([ "kept first try" ] * 2)
    expect(sections.map { |entry| entry["section"] }).to all(include("support_mode" => "guided", "snippet" => a_kind_of(String)))
    expect(sections.flat_map { |entry| entry["section"].keys.grep(/\Afile_/) }).to be_empty
    expect(run.report.first).to include("code_review test_file")
  end

  it "drafts every pinned PR Review as a Guided PR Review, while the format is not offered" do
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    run = measure(count: 2, kinds: [ ExerciseSection::CodeReview ], review_type: "pr_review")
    run.call("ignored")

    sections = kept.last["sections"]
    expect(sections.map { |entry| entry["outcome"] }).to eq([ "kept first try" ] * 2)
    expect(sections.map { |entry| entry["section"] }).to all(include("support_mode" => "guided", "review_variant" => "pr_review"))
    expect(sections.map { |entry| entry["section"]["parts"].last["id"] }).to all(eq("synthesis"))
    expect(run.report.first).to include("code_review pr_review")
  end

  it "drafts every pinned multi-file section in Guided mode, with files from mid-level up" do
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    measure(count: 2, kinds: [ ExerciseSection::CodeReview ], review_type: "multi_file").call("ignored")

    junior, mid_level = kept.last["sections"]
    expect([ junior["rung"], mid_level["rung"] ]).to eq(%w[junior mid_level])
    expect([ junior, mid_level ].map { |entry| entry["outcome"] }).to eq([ "kept first try" ] * 2)
    expect(mid_level["section"]).to include("support_mode" => "guided", "file_2_path" => a_kind_of(String))
    expect(ExerciseSection::GuidedSteps.read(mid_level["section"]).map(&:id)).to eq(%w[part_1 part_2 part_3 synthesis])
  end

  ExerciseSection::CodeReview::Guided::STEPPED_MODES.each do |mode|
    it "draws every pinned #{mode} section's concept from the vocabulary the #{mode} prompt prints" do
      asked = []
      allow(ExerciseDraft).to receive(:retry_section) do |draft, kind, concept, **|
        asked << [ draft.kind_rungs.fetch(kind.key), concept ]
        raise ProviderError::InvalidResponseError, "stopped before the provider"
      end
      run = measure(count: described_class::COUNTS[:most], kinds: [ ExerciseSection::CodeReview ], review_type: mode.to_s)

      run.call

      expect(asked.size).to eq(described_class::COUNTS[:most])
      asked.each do |rung, concept|
        expect(ConceptVocabulary.selectable_for_section("code_review", "ruby_rails", mode: mode, rung: rung)).to include(concept)
      end
    end
  end

  it "takes the plan bound's concepts from the same vocabulary the pinned prompt prints" do
    asked = []
    allow(ExerciseDraft).to receive(:retry_section).and_wrap_original do |original, draft, kind, concept, **options|
      asked << [ draft.kind_rungs.fetch(kind.key), concept ]
      original.call(draft, kind, concept, **options)
    end

    measure(count: 1, kinds: [ ExerciseSection::CodeReview ], review_type: "schema_review").plan

    expect(asked.map(&:first)).to eq(KindDifficulty::LEVELS)
    asked.each do |rung, concept|
      expect(ConceptVocabulary.selectable_for_section("code_review", "ruby_rails", mode: :schema_review, rung: rung)).to include(concept)
    end
  end

  it "names every section's end from one fixed list" do
    kept = { status: :keep, retries: 0, dropped: false, fallback: nil }
    {
      [ kept, {} ] => "kept first try",
      [ kept.merge(status: :edit), {} ] => "kept first try",
      [ kept.merge(retries: 1), {} ] => "kept after retry",
      [ kept.merge(fallback: "truncated"), {} ] => "kept unjudged",
      [ kept.merge(retries: 1, fallback: "invalid_output"), {} ] => "kept unjudged",
      [ kept.merge(status: :reject, retries: 1, dropped: true), nil ] => "dropped",
      [ kept.merge(fallback: "invalid_output", dropped: true), nil ] => "dropped",
      [ kept.merge(status: :reject, unusable: true, dropped: true), nil ] => "first draft refused",
      [ kept.merge(retries: 1, unusable: true), {} ] => "first draft refused",
      [ nil, nil ] => "first draft failed"
    }.each do |(outcome, shipped), name|
      expect(described_class.outcome_name(outcome, shipped)).to eq(name), "#{outcome.inspect} should be #{name}"
      expect(described_class::OUTCOMES).to include(name)
    end
  end

  it "prints a plan with each kind's most calls and a cost bound, and makes no call" do
    measure(count: 3, kinds: described_class.kinds(%w[pattern architecture])).plan

    expect(prompts).to be_empty
    expect(out.string).to include("pattern: 3 sections", "architecture: 3 sections", "at most 12 calls", "total bound: $")
  end

  it "counts one more judge call for a format whose judge re-judges an edit, in the plan and the section bound" do
    allow(KeySampleDrafts).to receive(:bound).and_return(1.0)
    retries = DailyPlan::DAILY_JUDGE_RETRIES

    { "pr_review" => 1, "multi_file" => 0, "test_file" => 0 }.each do |type, edit_checks|
      calls = (1 + retries) * 2 + edit_checks
      run = measure(count: 1, kinds: [ ExerciseSection::CodeReview ], review_type: type)
      run.plan

      expect(run.send(:section_bound, ExerciseSection::CodeReview)).to eq(calls), type
      expect(out.string).to include("at most #{calls} calls"), type
    end
  end

  it "bounds a Guided PR Review section by PR Review's own judge request" do
    judged = []
    allow(PrReviewPrompt).to receive(:judge).and_wrap_original { |original, **options| original.call(**options).tap { judged << options[:section] } }

    measure(count: 1, kinds: [ ExerciseSection::CodeReview ], review_type: "pr_review").plan

    expect(judged.size).to eq(KindDifficulty::LEVELS.size)
    expect(judged).to all(include("review_variant" => "pr_review", "support_mode" => "guided"))
    expect(judged.map { |section| ExerciseSection::GuidedSteps.read(section).map(&:id) }).to all(eq(%w[part_1 part_2 part_3 synthesis]))
  end

  it "refuses a count outside its range" do
    expect { measure(count: 0) }.to raise_error(ArgumentError, /--count must be 1 to 30/)
  end

  it "drafts Guided sections on the retry route, judges them, and counts the steps a learner would see" do
    run = measure
    stopped = run.call

    tally = tally_of(run)
    expect(stopped).to be_nil
    expect(prompts).to eq(%w[retry_section judge_section retry_section judge_section])
    expect([ tally.sections, tally.outcomes ]).to eq([ 2, { "kept first try" => 2 } ])
    expect(tally.verdicts).to eq("keep" => 2)
    expect(tally.step_counts).to eq(3 => 2)
    expect([ tally.choice_steps, tally.written_steps, tally.synthesis ]).to eq([ 4, 2, 2 ])
    expect([ tally.drafts, tally.scaffolds ]).to eq([ 2, 0 ])
  end

  it "pitches the sections at each rung in turn, for a user at that rung, and spreads the concepts across the vocabulary" do
    seen = []
    allow(ForcedConceptDrafts).to receive(:rung_draft).and_wrap_original do |original, *args, **options|
      seen << [ args[0].skill_level, args[2] ]
      original.call(*args, **options)
    end
    levels = KindDifficulty::LEVELS

    run = measure(count: levels.size)
    run.call

    expect(seen.last(levels.size)).to eq(levels.map { |rung| [ rung, rung ] })
    expect(concepts).to eq(levels.each_with_index.map { |rung, index| KeySampleDrafts.concept_for(kind, "ruby_rails", index, rung) })
    expect(concepts.uniq.size).to eq(levels.size)
    expect(tally_of(run).by_rung).to eq(levels.index_with { { "kept first try" => 1 } })
  end

  it "asks for Guided mode in the prompt and stamps it on the section" do
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    measure(count: 1).call("ignored")

    expect(kept.last["sections"].sole["section"]).to include("support_mode" => "guided")
  end

  it "writes a dropped section to --out with its rung and outcome and no section" do
    verdicts.push(reject, reject)
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    measure(count: 1).call("ignored")

    expect(kept.last["sections"].sole.except("judge")).to eq("kind" => "pattern", "rung" => KindDifficulty::LEVELS.first, "outcome" => "dropped",
                                                            "section" => nil, "refusals" => [])
  end

  it "saves a dropped section's judged drafts and the judge's replies to --out, with each pass's principle" do
    verdicts.push(reject, reject)
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    measure(count: 1).call("ignored")

    judge = kept.last["sections"].sole["judge"]
    expect(judge.slice("principle", "fallback")).to eq("principle" => "reasoning_failure", "fallback" => nil)
    expect(judge["passes"].map { |pass| pass.slice("status", "principle", "fallback", "reply") })
      .to eq([ { "status" => "reject", "principle" => "reasoning_failure", "reply" => reject } ] * 2)
    expect(judge["passes"].map { |pass| pass["section"] }).to all(include("concept", "parts"))
  end

  it "saves a judge failure's reason and detail, and for a PR Review the failure drops, the reply it could not read" do
    verdicts.push({ "status" => "keep" })
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    measure(count: 1, kinds: [ ExerciseSection::CodeReview ], review_type: "pr_review", support: "independent").call("ignored")

    entry = kept.last["sections"].sole
    expect(entry["outcome"]).to eq("dropped")
    expect(entry["judge"].slice("principle", "fallback")).to eq("principle" => nil, "fallback" => "invalid_output")
    pass = entry["judge"]["passes"].sole
    expect(pass.slice("fallback", "detail", "reply")).to eq("fallback" => "invalid_output", "detail" => "invalid PR Review verdict fields",
                                                            "reply" => { "status" => "keep" })
    expect(pass["section"]).to include("review_variant" => "pr_review", "answer_key" => a_kind_of(Hash))
  end

  it "saves the judged drafts and replies of a dropped section whose first draft the boundary refused" do
    drafted.push(->(section) { section.except("parts") })
    verdicts.push(reject, reject)
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    measure(count: 1).call("ignored")

    entry = kept.last["sections"].sole
    expect([ entry["outcome"], entry["section"] ]).to eq([ "first draft refused", nil ])
    expect(entry["judge"]["passes"]).to be_present
    expect(entry["judge"]["passes"]).to all(include("section", "reply"))
  end

  it "keeps each pass's status, principle and reply for a section that shipped, with no draft" do
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    measure(count: 1).call("ignored")

    judge = kept.last["sections"].sole["judge"]
    expect(judge.slice("principle", "fallback")).to eq("principle" => nil, "fallback" => nil)
    expect(judge["passes"].sole.keys).to contain_exactly("status", "principle", "reply")
    expect(judge["passes"].sole).to include("status" => "keep", "reply" => be_present)
  end

  it "reports each boundary refusal's message beside its code, for first drafts and retries, in the report and in --out" do
    drafted.push(->(section) { section.except("parts") }, ->(section) { section.merge("parts" => section["parts"].first(1)) })
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    run = measure(count: 1)
    report = run.report(run.call("ignored")).join("\n")

    first = "No usable section left: Guided pattern has no usable steps and synthesis: parts is not a list"
    retried = "No usable section left: Guided pattern has no usable steps and synthesis: has 1 step, needs 3-4"
    expect(tally_of(run).refusal_messages).to eq("parts_unusable: #{first}" => 1, "parts_unusable: #{retried}" => 1)
    expect(report).to include("boundary messages: parts_unusable: #{first} (1); parts_unusable: #{retried} (1)")
    refusals = kept.last["sections"].sole["refusals"]
    expect(refusals.map { |refusal| refusal.slice("code", "message", "failure") })
      .to eq([ { "code" => "parts_unusable", "message" => first, "failure" => nil },
               { "code" => "parts_unusable", "message" => retried, "failure" => nil } ])
    expect(refusals.first["draft"]).not_to have_key("parts")
    expect(refusals.last["draft"]["parts"].size).to eq(1)
  end

  it "saves a refused PR Review draft to --out with the failed check it names, and shows only the name in the report" do
    drafted.push(->(section) { section.merge("answer_key" => section["answer_key"].merge("reason" => "r" * 401)) })
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    run = measure(count: 1, kinds: [ ExerciseSection::CodeReview ], review_type: "pr_review")
    report = run.report(run.call("ignored")).join("\n")

    refusal = kept.last["sections"].sole["refusals"].first
    expect(refusal.slice("code", "failure")).to eq("code" => "pr_review_key_invalid", "failure" => "reason_unusable")
    expect(refusal["message"]).to end_with("(reason_unusable)")
    expect(refusal.dig("draft", "answer_key", "reason")).to eq("r" * 401)
    expect(report).to include("(reason_unusable)")
    expect(report).not_to include("r" * 401)
  end

  it "measures Independent PR Review in the same run style when --support asks for it" do
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    run = measure(count: 2, kinds: [ ExerciseSection::CodeReview ], review_type: "pr_review", support: "independent")
    run.call("ignored")

    sections = kept.last["sections"]
    expect(sections.map { |entry| entry["outcome"] }).to eq([ "kept first try" ] * 2)
    expect(sections.map { |entry| entry["section"] }).to all(include("support_mode" => "independent", "review_variant" => "pr_review"))
    expect(sections.map { |entry| entry["section"] }).to all(satisfy { |section| !section.key?("parts") })
    expect(prompts.select { |purpose| purpose == "retry_section" }.size).to eq(2)
    expect(run.report.first).to include("code_review pr_review independent")
    expect(run.report.join("\n")).to include("kept sections' steps: none")
  end

  it "takes Guided or Independent support and refuses anything else" do
    expect(described_class.support(nil)).to eq("guided")
    expect(described_class.support("independent")).to eq("independent")
    expect { described_class.support("solo") }.to raise_error(ArgumentError, /--support must be guided or independent/)
  end

  it "names a first draft the boundary refuses as its own outcome, left out of the kept rate, and counts what a retry would save" do
    drafted.push(->(section) { section.except("parts") })

    run = measure(count: 1)
    run.call
    tally = tally_of(run)

    expect(tally.refusals).to eq("parts_unusable" => 1)
    expect([ tally.outcomes, tally.saved_by_retry, tally.kept, tally.kept_rate_sections ]).to eq([ { "first draft refused" => 1 }, 1, 0, 0 ])
    expect(prompts).to eq(%w[retry_section retry_section judge_section])
  end

  it "counts a first draft the provider declines against its section, with its reason, and goes on to the next" do
    stops.push(%w[retry_section refusal])

    run = measure(count: 2)
    stopped = run.call
    tally = tally_of(run)

    expect(stopped).to be_nil
    expect(tally.outcomes).to eq("first draft failed" => 1, "kept first try" => 1)
    expect([ tally.first_draft_failures, tally.refusals ]).to eq([ { "refusal" => 1 }, { "refusal" => 1 } ])
  end

  it "counts a judge reply that ends early by its fallback reason, beside the section it left unjudged" do
    stops.push(%w[judge_section max_tokens])

    run = measure(count: 1)
    run.call
    tally = tally_of(run)

    expect([ tally.outcomes, tally.judge_failures ]).to eq([ { "kept unjudged" => 1 }, { "truncated" => 1 } ])
  end

  it "keeps a rejected draft's retry and counts the reject principle" do
    verdicts.push(reject)

    run = measure(count: 1)
    run.call
    tally = tally_of(run)

    expect(tally.verdicts).to eq("reject" => 1, "keep" => 1)
    expect(tally.principles).to eq("reasoning_failure" => 1)
    expect(tally.outcomes).to eq("kept after retry" => 1)
  end

  it "drops a section rejected on every try, and goes on to the next" do
    verdicts.push(reject, reject)

    run = measure(count: 2)
    run.call

    expect(tally_of(run).outcomes).to eq("dropped" => 1, "kept first try" => 1)
  end

  it "counts an answer_scaffold the provider sent, which the boundary drops" do
    drafted.push(->(section) { section.merge("answer_scaffold" => [ "Your approach:" ]) })
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    run = measure(count: 1)
    run.call("ignored")
    tally = tally_of(run)

    expect([ tally.drafts, tally.scaffolds ]).to eq([ 1, 1 ])
    expect(kept.last["sections"].sole["section"]).not_to have_key("answer_scaffold")
  end

  it "counts written steps only on Architecture" do
    run = measure(count: 1, kinds: [ ExerciseSection::Architecture ])
    run.call
    tally = tally_of(run)

    expect(tally.outcomes).to eq("kept first try" => 1)
    expect(tally.choice_steps).to eq(0)
    expect(tally.written_steps).to be_positive
  end

  context "when a call fails for a reason that isn't the reply's own" do
    let(:time_out) { "judge_section" }

    it "stops the run and says why" do
      run = measure
      stopped = run.call

      expect(stopped).to eq("Stopped: judge_section failed with ProviderError::TimeoutError, which isn't the reply's own failure")
      expect(tally_of(run).sections).to eq(0)
      expect(prompts.count("retry_section")).to eq(1)
    end

    it "prints the report with the stop, and says the section in flight has calls but no outcome" do
      measure.run

      expect(out.string).to include("=== pattern: 0 sections · 2 calls", "Stopped: judge_section failed",
                                    "its calls are counted above, its outcome is not")
    end
  end

  context "when the run is interrupted" do
    let(:interrupt) { "judge_section" }

    it "prints the report on that exit too, naming the error, and lets the error go on" do
      expect { measure.run }.to raise_error(Interrupt)
      expect(out.string).to include("=== measure_guided_steps: ruby_rails · 1 calls", "=== pattern: 0 sections · 1 calls",
                                    "drafts received 1", "Stopped: Interrupt", "its outcome is not")
    end
  end

  describe "the --out file on an early exit" do
    {
      "a cap stop before the first section" => { cap: true, kept: 0 },
      "a timeout on the first section" => { time_out: "judge_section", kept: 0 },
      "Ctrl-C on the first section" => { interrupt: "judge_section", raises: Interrupt, kept: 0 },
      "another error on the first section" => { fail_on: 1, raises: RuntimeError, kept: 0 },
      "another error on the second section" => { fail_on: 2, raises: RuntimeError, kept: 1 }
    }.each do |name, row|
      context "with #{name}" do
        let(:time_out)  { row[:time_out] }
        let(:interrupt) { row[:interrupt] }
        let(:service)   { described_class.service("sk-ant-test", usage, recorder, cap: (SpendCap.new(0.10, out) if row[:cap])) }

        it "holds valid JSON with every section finished so far, and says where it wrote" do
          finished = 0
          allow_any_instance_of(described_class::Tally).to receive(:section).and_wrap_original do |original, *args, **options|
            raise "boom" if (finished += 1) == row[:fail_on]

            original.call(*args, **options)
          end

          Dir.mktmpdir do |dir|
            path = KeySampleDrafts.reserve_out_path!(File.join(dir, "guided.json"))
            row[:raises] ? expect { measure.run(path) }.to(raise_error(row[:raises])) : measure.run(path)

            expect(JSON.parse(File.read(path))["sections"].size).to eq(row[:kept])
            expect(JSON.parse(File.read(path))).to eq("sections" => []) if row[:kept].zero?
            expect(out.string).to include("wrote #{path}")
          end
        end
      end
    end
  end

  it "writes no day, response, usage row or suggested concept, inside a read-only transaction" do
    allow(ReviewBaselineExport).to receive(:read_only).and_call_original

    expect { measure.call }.not_to change { [ DailyExercise.count, DailyResponse.count, ApiUsage.count, SuggestedConcept.count ] }
    expect(ReviewBaselineExport).to have_received(:read_only).at_least(:once)
    expect(usage.size).to eq(4)
  end

  it "reports counts per kind and never a key, an option or a step's text" do
    run = measure(count: 1, kinds: described_class.kinds(%w[pattern architecture]))
    report = run.report(run.call).join("\n")

    expect(report).to include("=== measure_guided_steps: ruby_rails · 4 calls", "=== pattern: 1 sections · 2 calls",
                              "=== architecture: 1 sections · 2 calls", "outcomes: kept first try 1",
                              "kept 1 of 1", "by rung: junior: kept first try 1", "first draft refused 0, of which a judged retry would have saved 0",
                              "refused at the boundary: none", "boundary messages: none", "keep 1, edit 0, reject 0 · judge failed: none",
                              "answer_scaffold sent 0 of 1", "3 steps 1", "synthesis 1 of 1", "retry_section median")
    expect(report).not_to include("parts_unexpected", "Stopped")
    texts = fixture["parts"].flat_map { |part| [ part["prompt"], part["best_option"], part["why"], *part["other_options"] ] }.compact
    texts.each { |text| expect(report).not_to include(text) }
  end

  describe "times every call the cost line counts, and no call that was never made" do
    refuses_calls = Class.new(SpendCap) do
      def check!(bound, what: "call")
        raise SpendCap::Reached, "the next call is refused" unless what == "section"
      end
    end
    {
      "a clean run" => {},
      "a declined draft" => { stops: [ %w[retry_section refusal] ] },
      "a cut-off draft" => { stops: [ %w[retry_section max_tokens] ] },
      "a cut-off judge reply" => { stops: [ %w[judge_section max_tokens] ] },
      "a timed-out judge call" => { time_out: "judge_section" },
      "a cap that stops before the section" => { cap: ->(out) { SpendCap.new(0.10, out) } },
      "a cap that refuses one call" => { cap: ->(out) { refuses_calls.new(1.0, out) } }
    }.each do |name, row|
      context "with #{name}" do
        let(:time_out) { row[:time_out] }
        let(:service)  { described_class.service("sk-ant-test", usage, recorder, cap: row[:cap]&.call(out)) }

        before { stops.push(*row[:stops]) }

        it "has as many latency samples per purpose as usage rows" do
          run = measure(count: 1)
          run.run

          expect(tally_of(run).call_seconds.transform_values(&:size)).to eq(usage.map { |call| call[:purpose] }.tally)
        end
      end
    end

    it "reports a declined draft's call in the kind's latency" do
      stops.push(%w[retry_section refusal])

      measure(count: 1).run

      expect(out.string).to include("=== pattern: 1 sections · 1 calls", "retry_section median")
      expect(out.string).not_to include("no calls")
    end
  end

  it "reports the median as the middle value, or the mean of the two middle values" do
    {
      [] => "x none",
      [ 3.0 ] => "x median 3.0s, max 3.0s",
      [ 1.0, 9.0 ] => "x median 5.0s, max 9.0s",
      [ 9.0, 1.0, 5.0 ] => "x median 5.0s, max 9.0s",
      [ 1.0, 2.0, 4.0, 9.0 ] => "x median 3.0s, max 9.0s",
      (1..10).map(&:to_f) => "x median 5.5s, max 10.0s"
    }.each do |seconds, line|
      expect(described_class::Report.timing("x", seconds)).to eq(line), "#{seconds.inspect} should give #{line}"
    end
  end

  describe "with a spend cap" do
    let(:capped) { described_class.service("sk-ant-test", usage, recorder, cap: SpendCap.new(0.10, out)) }

    it "stops before a section whose worst case could pass it, with no call made" do
      run = measure(with: capped)
      stopped = run.call

      expect(prompts).to be_empty
      expect(tally_of(run).sections).to eq(0)
      expect(stopped).to match(/next section could cost up to \$\d+\.\d\d.*\$0\.10 cap/)
    end
  end
end
