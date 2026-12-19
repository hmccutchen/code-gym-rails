require "rails_helper"
require Rails.root.join("script/key_sample_drafts")

RSpec.describe KeySampleDrafts do
  let(:out)      { StringIO.new }
  let(:usage)    { [] }
  let(:kind)     { ExerciseSection::SecurityReview }
  let(:prompts)  { [] }
  let(:verdicts) { [] }
  let(:solves)   { [] }
  let(:bodies)   { [] }
  let(:planted)  { nil }
  let(:tokens_out) { 30 }
  let(:time_out)   { nil }
  let(:extra_fields) { {} }
  let(:service)  { described_class.service("sk-ant-test", usage) }
  let(:dir)      { Dir.mktmpdir }
  let(:path)     { described_class.reserve_out_path!(File.join(dir, "keys.json")) }

  after { FileUtils.rm_rf(dir) }

  def drafts(count: 2, language: "ruby_rails", triage: false)
    described_class.new(kind: kind, language: language, count: count, service: service, out: out, triage: triage)
  end

  def reject = { "status" => "reject", "principle" => "underdetermined", "evidence" => "e", "reason" => "r" }

  def written = JSON.parse(File.read(path))

  # A single-section retry carries the concept it was asked for, as a provider following the fixed-concept line would.
  before do
    seen, queued, solved, sent, key, written_out, timing_out = prompts, verdicts, solves, bodies, planted, tokens_out, time_out
    extra = extra_fields
    connection = Faraday.new do |f|
      f.adapter :test do |stub|
        stub.post(ClaudeService::API_URL) do |env|
          sent << env.body
          body    = JSON.parse(env.body)
          system  = body["system"].is_a?(Array) ? body["system"].first["text"] : body["system"]
          prompt  = body["messages"].last["content"]
          concept = prompt[/concept must be exactly `([^`]+)`/, 1]
          purpose = concept ? "retry_section" : (system == KeyTriage::SYSTEM ? KeyTriage::PURPOSE : purpose_for(system))
          seen << purpose
          raise Faraday::TimeoutError, "read timeout" if purpose == timing_out
          if purpose == KeyTriage::PURPOSE
            text = (solved.shift || { "issue" => FakeService::EXERCISE_PROBLEM_SET.dig("code_review", "answer_key", "issue"), "fix" => "f" }).to_json
          else
            text = FakeService.new("unused").send(:call, AiService.request_for(purpose, system: system, prompt: prompt))[:text]
          end
          if concept
            drafted = JSON.parse(text).fetch(kind.key).merge("concept" => concept).merge(extra)
            drafted["answer_key"] = key if key
            text = { kind.key => drafted }.to_json
          elsif purpose == "judge_section" && queued.any?
            text = queued.shift.to_json
          end
          [ 200, {}, { "content" => [ { "type" => "text", "text" => text } ],
                       "usage" => { "input_tokens" => 70, "output_tokens" => written_out } }.to_json ]
        end
      end
    end
    allow_any_instance_of(ClaudeService).to receive(:build_connection).and_return(connection)
  end

  it "drafts each section through the retry and judge routes, and writes key-sheet entries with the judge's outcome" do
    result = drafts.call(path)

    expect(prompts).to eq(%w[retry_section judge_section retry_section judge_section])
    expect(result.entries.size).to eq(2)
    expect(written["sections"].first).to include("kind" => "security_review", "language" => "ruby_rails", "judge" => "keep",
                                                 "answer_key" => FakeService::EXERCISE_PROBLEM_SET.dig("security_review", "answer_key"))
    expect(written["sections"].first["shown"]).to eq("snippet" => FakeService::EXERCISE_PROBLEM_SET.dig("security_review", "snippet"))
  end

  it "pitches the kept sections at each rung in turn and meets every concept at every rung" do
    entries = drafts(count: 8).call(path).entries

    expect(entries.map { |entry| entry["rung"] }).to eq(KindDifficulty::LEVELS * 2)
    expect(entries.map { |entry| entry.values_at("rung", "concept") }.uniq.size).to eq(8)
  end

  it "shares its rung and concept rotation as class methods, for the other drafting scripts" do
    concepts = ConceptVocabulary.selectable_for_section(kind.key, "ruby_rails", mode: nil, rung: "junior") - [ "other" ]
    levels = KindDifficulty::LEVELS

    expect((0...levels.size * 2).map { |index| described_class.rung_for(index) }).to eq(levels * 2)
    first_pass = (0...concepts.size).map { |index| described_class.concept_for(kind, "ruby_rails", index, "junior") }
    expect(first_pass).to eq(concepts)
    shifted = concepts.size.lcm(levels.size)
    expect(described_class.concept_for(kind, "ruby_rails", shifted, "junior")).to eq(concepts[1 % concepts.size])
  end

  vocabularies = ExerciseSection.all.map { |section| [ section, nil ] } +
                 ExerciseSection::CodeReview::Guided::STEPPED_MODES.map { |mode| [ ExerciseSection::CodeReview, mode ] }
  vocabularies.each do |section, mode|
    it "meets every #{section.key}#{" #{mode}" if mode} concept at every rung within the vocabulary's size times the rungs" do
      levels = KindDifficulty::LEVELS
      levels.each_with_index do |rung, position|
        concepts = ConceptVocabulary.selectable_for_section(section.key, "ruby_rails", mode: mode, rung: rung) - [ "other" ]
        indexes = (0...concepts.size * levels.size).select { |index| index % levels.size == position }
        drawn = indexes.map { |index| described_class.concept_for(section, "ruby_rails", index, rung, mode: mode) }

        expect(drawn.uniq).to match_array(concepts), "#{rung} never drew #{(concepts - drawn).join(', ')}"
      end
    end
  end

  it "gives a rejected draft's rung to the next draft, so a rejection doesn't skip a rung" do
    verdicts.push(reject)

    expect(drafts(count: 1).call(path).entries.sole["rung"]).to eq(KindDifficulty::LEVELS.first)
  end

  it "writes no day, response, usage row or suggested concept, inside a read-only transaction" do
    allow(ReviewBaselineExport).to receive(:read_only).and_call_original

    expect { drafts.call(path) }.not_to change { [ DailyExercise.count, DailyResponse.count, ApiUsage.count, SuggestedConcept.count ] }
    expect(ReviewBaselineExport).to have_received(:read_only)
    expect(usage.size).to eq(4)
  end

  it "leaves out a rejected draft and drafts another, within the attempt cap" do
    verdicts.push(reject)

    result = drafts(count: 1).call(path)

    expect(result.entries.size).to eq(1)
    expect(result.rejected).to eq(1)
    expect(prompts.count("retry_section")).to eq(2)
  end

  it "stops at the attempt cap when every draft is rejected" do
    verdicts.push(*Array.new(4) { reject })

    expect(drafts(count: 1).call(path).entries).to be_empty
    expect(prompts.count("retry_section")).to eq(described_class::ATTEMPTS_PER_SECTION)
  end

  it "applies a judge's prose edit, as a judged day would ship it" do
    verdicts.push({ "status" => "edit", "issues" => [ { "type" => "padding", "evidence" => "e" } ],
                    "fields" => { "question" => "Edited question?" } })

    expect(drafts(count: 1).call(path).entries.sole).to include("judge" => "edit", "question" => "Edited question?")
  end

  it "counts a draft whose key ingest dropped, and leaves it out without judging it" do
    allow(kind).to receive(:normalize_planted_key).and_return(nil)

    result = drafts(count: 1).call(path)

    expect(result.keyless).to eq(described_class::ATTEMPTS_PER_SECTION)
    expect(result.entries).to be_empty
    expect(prompts).not_to include("judge_section")
  end

  [ ProviderError::InvalidResponseError.new("bad"), Timeout::Error.new("slow") ].each do |error|
    it "counts a draft that fails with #{error.class}, and keeps going" do
      calls = 0
      allow(service).to receive(:judge_section).and_wrap_original do |original, *args, **options|
        (calls += 1) == 1 ? raise(error) : original.call(*args, **options)
      end

      result = drafts(count: 1).call(path)

      expect(result.failed).to eq([ "#{error.class}: #{error.message}" ])
      expect(result.entries.size).to eq(1)
    end
  end

  it "keeps every section already drafted when the run is interrupted" do
    calls = 0
    allow(service).to receive(:judge_section).and_wrap_original do |original, *args, **options|
      (calls += 1) == 2 ? raise(Interrupt) : original.call(*args, **options)
    end

    expect { drafts(count: 3).call(path) }.to raise_error(Interrupt)
    expect(written["sections"].size).to eq(1)
  end

  it "prints a plan with the draft count, the most calls and a cost bound, and makes no call" do
    drafts(count: 3).plan

    expect(prompts).to be_empty
    expect(out.string).to include("security_review", "3 sections", "at most 12 calls", "$")
  end

  it "measures the plan's retry input from the prompt a real retry sends, ladders included" do
    sent = []
    plan = DailyPlan.for(User.new, language: "ruby_rails")
    allow(DailyPlan).to receive(:for).and_return(plan)
    allow_any_instance_of(ClaudeService).to receive(:request_body).and_wrap_original do |original, request|
      sent << "#{request.system}#{request.prompt}" if request.purpose == "retry_section"
      original.call(request)
    end

    measured = drafts.send(:retry_input_chars, KindDifficulty::LEVELS.first)
    drafts(count: 1).call(path)

    expect(measured).to eq(sent.first.size)
  end

  it "drafts only the keyed kinds: the three read from drafts, and code_review" do
    expect([ *described_class::KINDS, described_class::TRIAGE_KIND ]).to all(satisfy(&:planted_key?))
    expect { described_class.new(kind: ExerciseSection::Pattern, language: "ruby_rails", count: 1, service: service, out: out) }
      .to raise_error(ArgumentError, /isn't drafted/)
  end

  context "with --mode bug_hunt" do
    let(:kind) { ExerciseSection::CodeReview }
    let(:extra_fields) do
      { "purpose" => "Remove every even number from nums.", "snippet" => "def remove_evens(nums)\n  nums.reject(&:even?)\nend",
        "diagram" => "" }
    end
    let(:planted) do
      { "issue" => "`def remove_evens(nums)` keeps the wrong items.", "why_it_matters" => "w", "fix" => "f",
        "witness" => { "call" => "remove_evens([1, 2])", "expected" => "[1]", "returns" => "[2]" },
        "fixed_snippet" => "def remove_evens(nums) = nums.reject(&:even?)" }
    end
    let(:ruby_entries) { BugHuntGotchas.for_language("ruby_rails") }

    def hunt(count: 2, entries: nil, language: "ruby_rails")
      described_class.new(kind: kind, language: language, count: count, service: service, out: out, bug_hunt: true, entries: entries)
    end

    it "prints a plan naming the mode, the entries and a bound, and makes no call" do
      hunt(count: 11).plan

      expect(prompts).to be_empty
      expect(out.string).to include("code_review (bug_hunt)", "11 sections", "entries: #{ruby_entries.map(&:id).join(', ')}", "$")
    end

    it "drafts one kept section per registry entry, in list order, each on a bug_hunt plan with the entry's trap and concept" do
      plans = []
      allow(ForcedConceptDrafts).to receive(:rung_draft).and_wrap_original do |original, *args, **options|
        plans << options[:plan]
        original.call(*args, **options)
      end

      result = hunt(count: 3).call(path)

      expect(result.entries.map { |entry| entry["registry_id"] }).to eq(ruby_entries.first(3).map(&:id))
      expect(result.entries.map { |entry| entry["concept"] }).to eq(ruby_entries.first(3).map(&:concept))
      expect(result.entries.first).to include("purpose" => "Remove every even number from nums.")
      expect(result.entries.first.dig("answer_key", "witness", "returns")).to eq("[2]")
      expect(plans.map(&:code_review_mode).uniq).to eq([ :bug_hunt ])
      expect(plans.map(&:code_review_gotcha)).to eq(ruby_entries.first(3))
      expect(plans.map(&:code_review_files).uniq).to eq([ :single ])
      expect(plans.map(&:code_review_source).uniq).to eq([ nil ])
    end

    it "drafts the same entry again after a rejection" do
      verdicts << reject

      result = hunt(count: 2).call(path)

      expect(result.rejected).to eq(1)
      expect(result.entries.map { |entry| entry["registry_id"] }).to eq(ruby_entries.first(2).map(&:id))
    end

    it "drafts only the named entries, in the order given, for a partial re-measure" do
      result = hunt(count: 2, entries: %w[rb_to_i_silent rb_memo_falsy]).call(path)

      expect(result.entries.map { |entry| entry["registry_id"] }).to eq(%w[rb_to_i_silent rb_memo_falsy])
    end

    it "refuses an entry the language's registry doesn't hold, and a count past the entries" do
      expect { hunt(entries: %w[js_var_in_loop]) }.to raise_error(ArgumentError, /isn't a ruby_rails bug_hunt entry/)
      expect { hunt(count: 12) }.to raise_error(ArgumentError, /1 to 11/)
    end

    it "refuses the mode with --triage, on another kind, and --entries without the mode" do
      expect { described_class.new(kind: kind, language: "ruby_rails", count: 1, service: service, out: out, triage: true, bug_hunt: true) }
        .to raise_error(ArgumentError, /bug_hunt/)
      expect { described_class.new(kind: ExerciseSection::SecurityReview, language: "ruby_rails", count: 1, service: service, out: out,
                                   bug_hunt: true) }.to raise_error(ArgumentError, /bug_hunt/)
      expect { described_class.new(kind: kind, language: "ruby_rails", count: 1, service: service, out: out, entries: %w[rb_memo_falsy]) }
        .to raise_error(ArgumentError, /--entries needs/)
    end
  end

  context "with --triage" do
    let(:kind) { ExerciseSection::CodeReview }
    let(:key_issue) { FakeService::EXERCISE_PROBLEM_SET.dig("code_review", "answer_key", "issue") }

    def triage(count: 3) = drafts(count: count, triage: true)

    it "solves each kept section after its judge, and writes the outcome, mode and solver reply" do
      result = triage(count: 1).call(path)

      expect(prompts).to eq([ "retry_section", "judge_section", KeyTriage::PURPOSE ])
      expect(result.entries.sole).to include("code_review_mode" => "application_code", "triage" => "agree", "key_lines" => { "snippet" => [ "2" ] },
                                             "solver" => { "issue" => key_issue, "fix" => "f" })
    end

    it "cycles the modes across a 30-section run, each draft toy and single-file with a concept from its mode's vocabulary" do
      plans = []
      allow(ForcedConceptDrafts).to receive(:rung_draft).and_wrap_original do |original, *args, **options|
        plans << options[:plan]
        original.call(*args, **options)
      end

      entries = triage(count: 30).call(path).entries

      expect(entries.map { |entry| entry["code_review_mode"] }).to eq(KeyTriage::MODES.map(&:to_s) * 10)
      expect(plans.map(&:code_review_mode).tally.values).to all(be >= 10)
      expect(plans.map { |plan| [ plan.code_review_source, plan.code_review_files ] }.uniq).to eq([ [ nil, :single ] ])
      entries.each do |entry|
        vocabulary = ConceptVocabulary.selectable_for_section("code_review", "ruby_rails", mode: entry["code_review_mode"].to_sym, rung: entry["rung"])
        expect(vocabulary).to include(entry["concept"])
      end
    end

    context "with a sentinel in every answer-key field" do
      let(:planted) { %w[issue why_it_matters fix].index_with { |field| "SENTINEL-#{field} `customer.orders.sum(&:total_cents)`" } }

      it "never sends a key to the draft, the judge or the solve" do
        result = triage(count: 2).call(path)

        expect(result.entries.size).to eq(2)
        expect(result.entries.first["answer_key"].values.join).to include("SENTINEL")
        expect(bodies.size).to eq(6)
        expect(bodies).to all(satisfy { |body| !body.include?("SENTINEL") })
      end
    end

    it "writes every disagreement and unlocated section and one agreement per mode, and names a mode with none" do
      solves.push({ "issue" => key_issue, "fix" => "f" }, { "issue" => "`customers.each { |c| puts loyalty_tier(c) }`", "fix" => "f" },
                  { "issue" => "nothing quoted", "fix" => "f" })

      run    = triage(count: 3)
      result = run.call(path)

      expect(written["sections"].map { |entry| entry["triage"] }).to eq(%w[disagree unlocated agree])
      expect(written["summary"].last).to eq("no agreement to read for: test_file, schema_review")
      expect(run.summary(result).first).to eq("triage: agree 1 · disagree 1 · unlocated 1")
      expect(prompts.count(KeyTriage::PURPOSE)).to eq(3)
    end

    it "counts a solve that fails, and leaves its section out" do
      solves.push({ "issue" => "no fix" })

      result = triage(count: 1).call(path)

      expect(result.failed.sole).to start_with("ProviderError::InvalidResponseError")
      expect(result.entries.size).to eq(1)
    end

    it "routes the solve to the solver model at its pinned effort, Sonnet 5.5 unless another solver model is named" do
      triage(count: 1).call(path)
      expect(JSON.parse(bodies.last)).to include("model" => "claude-sonnet-5-5", "output_config" => include("effort" => "high"))

      bodies.clear
      opus = described_class.service("sk-ant-test", usage, solver_model: "claude-opus-5-5")
      described_class.new(kind: kind, language: "ruby_rails", count: 1, service: opus, out: out, triage: true).call(path)
      expect(JSON.parse(bodies.last)).to include("model" => "claude-opus-5-5", "output_config" => include("effort" => "high"))
      expect { described_class.service("sk-ant-test", usage, solver_model: "claude-haiku-4-5") }.to raise_error(ArgumentError, /solver model/)
    end

    it "prints a plan that counts the solve calls, and makes no call" do
      triage(count: 3).plan

      expect(prompts).to be_empty
      expect(out.string).to include("each kept one solved", "at most 18 calls", "$")
    end

    it "drafts code_review without --triage too, cycling the modes as toy single-file drafts, with no solve" do
      plans = []
      allow(ForcedConceptDrafts).to receive(:rung_draft).and_wrap_original do |original, *args, **options|
        plans << options[:plan]
        original.call(*args, **options)
      end

      result = drafts(count: 3).call(path)

      expect(prompts).to eq(%w[retry_section judge_section] * 3)
      expect(plans.map(&:code_review_mode)).to eq(KeyTriage::MODES)
      expect(plans.map { |plan| [ plan.code_review_source, plan.code_review_files ] }.uniq).to eq([ [ nil, :single ] ])
      expect(written["sections"].size).to eq(3)
      expect(written["sections"].first).not_to include("triage", "solver")
      expect(drafts.summary(result)).to eq([])
    end

    it "solves only code_review" do
      expect { described_class.new(kind: ExerciseSection::SecurityReview, language: "ruby_rails", count: 1, service: service, out: out, triage: true) }
        .to raise_error(ArgumentError, /code_review only/)
    end
  end

  describe "with a spend cap" do
    let(:capped) { described_class.service("sk-ant-test", usage, cap: SpendCap.new(limit, out)) }

    def run(count) = described_class.new(kind: kind, language: "ruby_rails", count: count, service: capped, out: out).call(path)

    context "when the first section alone could pass it" do
      let(:limit) { 0.10 }

      it "makes no call, writes the empty file and says why it stopped" do
        result = run(1)

        expect(prompts).to be_empty
        expect(result.stopped).to match(/next section could cost up to \$\d+\.\d\d.*\$0\.00 spent of the \$0\.10 cap/)
        expect(written).to include("sections" => [], "stopped" => result.stopped)
      end
    end

    context "when the draft and judge fit but the solve wouldn't" do
      let(:kind)  { ExerciseSection::CodeReview }
      let(:limit) { described_class.new(kind: kind, language: "ruby_rails", count: 1, service: service, out: out, triage: true).send(:section_bound) - 0.001 }
      let(:triage_run) { described_class.new(kind: kind, language: "ruby_rails", count: 1, service: capped, out: out, triage: true) }

      it "stops before the section starts, so no paid draft is thrown away" do
        result = triage_run.call(path)

        expect(prompts).to be_empty
        expect(result.stopped).to include("next section")
      end
    end

    describe ".worst_case_label" do
      it "names a timeout as one" do
        expect(described_class.worst_case_label("judge_section", { failure: "timeout", tokens_unknown: true }))
          .to eq("judge_section, timed out: counted at its worst case")
      end

      it "names a reply whose token counts could not be read as that, not as a timeout" do
        expect(described_class.worst_case_label("judge_section", { tokens_unknown: true }))
          .to eq("judge_section, token counts unreadable: counted at its worst case")
      end
    end

    context "when a call times out" do
      let(:limit)    { 5.0 }
      let(:time_out) { "judge_section" }

      it "counts the timed-out call at its worst case, since the provider may have billed it" do
        run(1)

        judged = usage.select { |call| call[:purpose] == "judge_section" }
        expect(judged).to all(include(cost: be > 0))
        expect(out.string).to include("(judge_section, timed out: counted at its worst case)")
      end
    end

    context "when spending reaches it partway" do
      let(:limit) { 0.40 }
      let(:tokens_out) { 15_000 }

      it "keeps what it drafted, stops before the call that could pass the cap, and prints the running cost" do
        result = run(2)

        expect(prompts).to eq(%w[retry_section judge_section])
        expect(result.entries.size).to eq(1)
        expect(result.stopped).to include("$0.40 cap")
        expect(out.string).to match(/\$0\.30 spent of \$0\.40 \(retry_section\)/)
      end
    end
  end

  it "refuses to bound a call on a model with no price, so the cap can't pass it as free" do
    expect { described_class.bound("claude-unpriced", 300, 100) }.to raise_error(ArgumentError, /no price/)
  end

  describe "an OpenAI model" do
    let(:openai) { described_class.service_class(usage, provider: OpenaiService, model: "gpt-6.2-sol").new("sk-proj-test") }

    it "lets --model pick the provider, and refuses a key, model or provider that doesn't fit" do
      expect(described_class.provider_for("sk-ant-test")).to eq(ClaudeService)
      expect(described_class.provider_for("sk-proj-test")).to eq(OpenaiService)
      expect(described_class.provider_for(described_class::PLAN_ONLY_KEY, "gpt-6.2-sol")).to eq(OpenaiService)
      expect(described_class.provider_for("sk-proj-test", "gpt-6.2-sol")).to eq(OpenaiService)
      expect(described_class.provider_for(described_class::PLAN_ONLY_KEY, "claude-sonnet-5-5")).to eq(ClaudeService)
      expect { described_class.provider_for("sk-ant-test", "gpt-6.2-sol") }.to raise_error(ArgumentError, /set OPENAI_API_KEY/)
      expect { described_class.provider_for("sk-proj-test", "claude-sonnet-5-5") }.to raise_error(ArgumentError, /set ANTHROPIC_API_KEY/)
      expect { described_class.provider_for("sk-proj-test", "gpt-6.1-sol") }.to raise_error(ArgumentError, /no price/)
      expect { described_class.provider_for("AIza-test") }.to raise_error(ArgumentError, /Anthropic or OpenAI key/)
      expect(described_class.provider_for(described_class::PLAN_ONLY_KEY)).to eq(ClaudeService)
    end

    [ "sk-ant-test ", " sk-proj-test", "sk-proj-test\n", "", "sk-ant-#{'a' * AiProvider::MAX_KEY_LENGTH}", "sk-ant-tést", "not-a-key" ].each do |key|
      [ nil, "gpt-6.2-sol" ].each do |model|
        it "refuses the unrecognized key #{key.inspect} with model #{model.inspect}, naming its variable and never the key" do
          expect { described_class.provider_for(key, model) }.to raise_error(ArgumentError) { |error|
            expect(error.message).to include("isn't a key any provider recognizes", described_class.key_variables(model).first)
            expect(error.message).not_to include("sk-") if key.include?("sk-")
          }
        end
      end
    end

    it "reads the key of the provider --model names, and the Anthropic key first without one" do
      both = { "ANTHROPIC_API_KEY" => "sk-ant-test", "OPENAI_API_KEY" => "sk-proj-test" }

      expect(described_class.key_from(both, "gpt-6.2-sol")).to eq("sk-proj-test")
      expect(described_class.key_from(both, nil)).to eq("sk-ant-test")
      expect(described_class.key_from(both.merge("ANTHROPIC_API_KEY" => ""), nil)).to eq("sk-proj-test")
      expect(described_class.key_from({ "ANTHROPIC_API_KEY" => "sk-ant-test" }, "gpt-6.2-sol")).to be_nil
    end

    it "keeps the key-sample service on Claude, and refuses a model its provider doesn't price" do
      expect(described_class.service("sk-proj-test", usage)).to be_a(ClaudeService)
      expect { described_class.service_class(usage, provider: ClaudeService, model: "gpt-6.2-sol") }
        .to raise_error(ArgumentError, /gpt-6.2-sol has no anthropic price/)
    end

    it "sends --model on every route and keeps each route's effort and reasoning allowance" do
      judge = openai.send(:request_body, AiService.request_for("judge_section", system: "s", prompt: "p", response_schema: { type: "object" }))
      draft = openai.send(:request_body, AiService.request_for("retry_section", system: "s", prompt: "p"))

      expect(judge).to include(model: "gpt-6.2-sol", reasoning: { effort: "low" },
                               max_output_tokens: CallProfiles::JUDGE_MAX_TOKENS + OpenaiService.judge_reasoning_allowance)
      expect(draft).to include(model: "gpt-6.2-sol", reasoning: { effort: "high" })
      expect(draft).not_to have_key(:max_output_tokens)
    end

    it "bounds an uncapped call at the model's output limit and a capped one at its cap plus reasoning allowance" do
      judge_route = OpenaiService::MODEL_FOR_PURPOSE.fetch("judge_section").merge(model: "gpt-6.2-sol")

      expect(described_class.output_ceiling({ model: "gpt-6.2-sol" }, nil, provider: OpenaiService)).to eq(128_000)
      expect(described_class.output_ceiling(judge_route, 2_000, provider: OpenaiService)).to eq(2_000 + OpenaiService.judge_reasoning_allowance)
      expect(described_class.output_ceiling(ClaudeService::MODEL_FOR_PURPOSE.fetch("judge_section"), nil)).to eq(ClaudeService::MAX_TOKENS)
    end

    it "prices a call from the provider's own table, and names the rates a run assumes" do
      call = { tokens_in: 1_000_000, tokens_out: 1_000_000, cache_read: 1_000_000, cache_write: 0 }

      expect(described_class.call_cost(call, "gpt-6.2-sol", provider: OpenaiService)).to eq(BigDecimal("12.1"))
      expect(described_class.call_cost(call, "gpt-6.2-sol")).to be_nil
      expect(openai.rates_lines(%w[retry_section judge_section])).to eq([
        "gpt-6.2-sol: $2.0 in / $10.0 out / $0.1 cached per million tokens, uncapped output up to 128000 tokens " \
        "(unconfirmed third-party list price, checked 2026-12-19)"
      ])
    end

    it "refuses, before any call, a route the script can't price or the provider can't build" do
      native = described_class.service_class(usage, provider: OpenaiService).new("sk-proj-test")
      opus   = described_class.service_class(usage, model: "claude-opus-5-5").new("sk-ant-test")

      expect(openai.check_routes!(%w[retry_section judge_section])).to be_nil
      expect { native.check_routes!(%w[retry_section judge_section]) }.to raise_error(ArgumentError, /gpt-6.1-sol has no price in this script/)
      expect { opus.check_routes!(%w[retry_section judge_section]) }.to raise_error(ArgumentError, /claude-opus-5-5 can't run judge_section/)
      expect(usage).to be_empty
    end

    context "when the capped service calls OpenAI" do
      let(:requests) { [] }
      let(:user)     { User.new }
      let(:cap)      { SpendCap.new(limit, out) }
      let(:limit)    { 5.0 }
      let(:capped)   { described_class.service_class(usage, cap: cap, provider: OpenaiService, model: "gpt-6.2-sol").new("sk-proj-test") }
      let(:judge)    { AiService.request_for("judge_section", system: "s", prompt: "p", response_schema: { type: "object" }) }
      let(:reply) do
        { "status" => "completed", "usage" => { "input_tokens" => 1_000, "output_tokens" => 2_000 },
          "output" => [ { "type" => "message", "role" => "assistant", "content" => [ { "type" => "output_text", "text" => "{}" } ] } ] }
      end

      def stub_openai(&answer)
        seen = requests
        connection = Faraday.new { |f| f.adapter(:test) { |stub| stub.post(OpenaiService::API_URL) { |env| seen << env.body && answer.call } } }
        allow_any_instance_of(OpenaiService).to receive(:build_connection).and_return(connection)
      end

      it "adds the reply's reported tokens at the list price to the cap's spending" do
        stub_openai { [ 200, {}, reply.to_json ] }

        capped.send(:call_and_log, user, judge)

        expect(usage.sole).to include(purpose: "judge_section", tokens_in: 1_000, tokens_out: 2_000, cost: BigDecimal("0.022"))
        expect(cap.spent).to be_within(1e-9).of(0.022)
      end

      it "counts a timed-out call at the request's full bound" do
        stub_openai { raise Faraday::TimeoutError, "read timeout" }

        expect { capped.send(:call_and_log, user, judge) }.to raise_error(ProviderError::TimeoutError)
        expect(cap.spent).to be_within(1e-9).of(described_class.request_bound(judge, capped.send(:route_for, "judge_section"), provider: OpenaiService))
        expect(out.string).to include("(judge_section, timed out: counted at its worst case)")
      end

      context "when the remaining cap can't cover the call's bound" do
        let(:limit) { 0.10 }

        it "stops before sending anything" do
          stub_openai { [ 200, {}, reply.to_json ] }

          expect { capped.send(:call_and_log, user, judge) }.to raise_error(SpendCap::Reached, /\$0\.10 cap/)
          expect(requests).to be_empty
          expect(cap.spent).to eq(0)
        end
      end
    end
  end

  it "refuses to run in production" do
    expect { described_class.refuse_production!(ActiveSupport::EnvironmentInquirer.new("production")) }
      .to raise_error(ArgumentError, /never in production/)
    expect(described_class.refuse_production!(ActiveSupport::EnvironmentInquirer.new("development"))).to be_nil
  end

  it "reserves a new output file outside the repository before any call" do
    expect(path).to eq(File.join(File.realpath(dir), "keys.json"))
    expect(File).to exist(path)
    expect { described_class.reserve_out_path!(path) }.to raise_error(ArgumentError, /already exists/)
    expect { described_class.reserve_out_path!(File.join(dir, "missing", "keys.json")) }.to raise_error(ArgumentError, /No directory/)
    expect { described_class.reserve_out_path!(Rails.root.join("tmp/keys.json").to_s) }.to raise_error(ArgumentError, /outside/)
  end

  it "refuses a path that reaches the repository through a symlink" do
    File.symlink(Rails.root.join("tmp").to_s, File.join(dir, "link"))

    expect { described_class.reserve_out_path!(File.join(dir, "link", "keys.json")) }.to raise_error(ArgumentError, /outside/)
  end

  it "prices the run from the routes the service calls, and says so when no call was made" do
    drafts(count: 1).call(path)

    expect(drafts.cost_line(usage)).to match(%r{\A2 calls · 140 in / 60 out · \$\d+\.\d\d\z})
    expect(drafts.cost_line([])).to eq("no calls made")
  end
end
