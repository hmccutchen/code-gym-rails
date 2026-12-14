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
  let(:time_out) { nil }
  let(:service)  { described_class.service("sk-ant-test", usage, recorder) }

  def measure(count: 2, kinds: [ kind ], with: service)
    described_class.new(kinds: kinds, language: "ruby_rails", count: count, service: with, recorder: recorder, usage: usage, out: out)
  end

  def reject = { "status" => "reject", "principle" => "reasoning_failure", "evidence" => "e", "reason" => "r" }

  def fixture = FakeService::Pattern::GUIDED

  # Each draft takes the next change queued in `drafted`, then carries the concept it was asked for.
  before do
    seen, queued, changes, timing_out = prompts, verdicts, drafted, time_out
    connection = Faraday.new do |f|
      f.adapter :test do |stub|
        stub.post(ClaudeService::API_URL) do |env|
          body    = JSON.parse(env.body)
          system  = body["system"].is_a?(Array) ? body["system"].first["text"] : body["system"]
          prompt  = body["messages"].last["content"]
          concept = prompt[/concept must be exactly `([^`]+)`/, 1]
          purpose = concept ? "retry_section" : purpose_for(system)
          seen << purpose
          raise Faraday::TimeoutError, "read timeout" if purpose == timing_out
          text = FakeService.new("unused").send(:call, AiService.request_for(purpose, system: system, prompt: prompt))[:text]
          if concept
            key = JSON.parse(text).keys.find { |candidate| prompt.include?(%("#{candidate}": {)) }
            section = JSON.parse(text).fetch(key).merge("concept" => concept)
            text = { key => (changes.shift || ->(drafted_section) { drafted_section }).call(section) }.to_json
          elsif purpose == "judge_section" && queued.any?
            text = queued.shift.to_json
          end
          [ 200, {}, { "content" => [ { "type" => "text", "text" => text } ], "usage" => { "input_tokens" => 70, "output_tokens" => 30 } }.to_json ]
        end
      end
    end
    allow_any_instance_of(ClaudeService).to receive(:build_connection).and_return(connection)
  end

  it "measures every kind with Guided steps but System Design, unless --kinds names some" do
    expect(described_class.kinds).to eq([ ExerciseSection::Pattern, ExerciseSection::Architecture ])
    expect(described_class.kinds(%w[architecture])).to eq([ ExerciseSection::Architecture ])
    expect { described_class.kinds(%w[system_design]) }.to raise_error(ArgumentError, /system_design isn't measured/)
    expect { described_class.kinds(%w[challenge]) }.to raise_error(ArgumentError, /challenge isn't measured/)
  end

  it "prints a plan with each kind's most calls and a cost bound, and makes no call" do
    measure(count: 3, kinds: described_class.kinds).plan

    expect(prompts).to be_empty
    expect(out.string).to include("pattern: 3 sections", "architecture: 3 sections", "at most 12 calls", "total bound: $")
  end

  it "refuses a count outside its range" do
    expect { measure(count: 0) }.to raise_error(ArgumentError, /--count must be 1 to 30/)
  end

  it "drafts Guided sections on the retry route, judges them, and counts the steps a learner would see" do
    tallies, stopped = measure.call

    tally = tallies.sole
    expect(stopped).to be_nil
    expect(prompts).to eq(%w[retry_section judge_section retry_section judge_section])
    expect([ tally.sections, tally.kept_first, tally.kept_after_retry, tally.dropped ]).to eq([ 2, 2, 0, 0 ])
    expect(tally.verdicts).to eq("keep" => 2)
    expect(tally.step_counts).to eq(3 => 2)
    expect([ tally.choice_steps, tally.written_steps, tally.synthesis ]).to eq([ 4, 2, 2 ])
    expect([ tally.drafts, tally.scaffolds ]).to eq([ 2, 0 ])
  end

  it "pitches the sections at each rung in turn and spreads the concepts across the vocabulary" do
    seen = []
    allow(ForcedConceptDrafts).to receive(:rung_draft).and_wrap_original do |original, *args, **options|
      seen << args[2]
      original.call(*args, **options)
    end

    measure(count: 4).call

    expect(seen.last(4)).to eq(KindDifficulty::LEVELS)
  end

  it "asks for Guided mode in the prompt and stamps it on the section" do
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    measure(count: 1).call("ignored")

    expect(kept.last["sections"].sole["section"]).to include("support_mode" => "guided")
  end

  it "counts a draft the boundary refuses, and keeps the judged retry production's loop makes" do
    drafted.push(->(section) { section.except("parts") })

    tally = measure(count: 1).call.first.sole

    expect(tally.refusals).to eq("parts_unusable" => 1)
    expect([ tally.kept_first, tally.kept_after_retry ]).to eq([ 0, 1 ])
    expect(prompts).to eq(%w[retry_section retry_section judge_section])
  end

  it "counts steps on a section that is to be Independent as parts_unexpected" do
    allow(ExerciseSection::Pattern).to receive(:guided_parts_refusal).and_return("parts_unexpected", nil)

    expect(measure(count: 1).call.first.sole.refusals).to eq("parts_unexpected" => 1)
  end

  it "keeps a rejected draft's retry and counts the reject principle" do
    verdicts.push(reject)

    tally = measure(count: 1).call.first.sole

    expect(tally.verdicts).to eq("reject" => 1, "keep" => 1)
    expect(tally.principles).to eq("reasoning_failure" => 1)
    expect(tally.kept_after_retry).to eq(1)
  end

  it "drops a section rejected on every try, and goes on to the next" do
    verdicts.push(reject, reject)

    tally = measure(count: 2).call.first.sole

    expect([ tally.dropped, tally.kept_first ]).to eq([ 1, 1 ])
  end

  it "counts an answer_scaffold the provider sent, which the boundary drops" do
    drafted.push(->(section) { section.merge("answer_scaffold" => [ "Your approach:" ]) })
    kept = []
    allow(File).to receive(:write) { |_path, json| kept << JSON.parse(json) }

    tally = measure(count: 1).call("ignored").first.sole

    expect([ tally.drafts, tally.scaffolds ]).to eq([ 1, 1 ])
    expect(kept.last["sections"].sole["section"]).not_to have_key("answer_scaffold")
  end

  it "counts written steps only on Architecture" do
    tally = measure(count: 1, kinds: [ ExerciseSection::Architecture ]).call.first.sole

    expect(tally.kept_first).to eq(1)
    expect(tally.choice_steps).to eq(0)
    expect(tally.written_steps).to be_positive
  end

  context "when a call fails for a reason that isn't the reply's own" do
    let(:time_out) { "judge_section" }

    it "stops the run and says why" do
      tallies, stopped = measure.call

      expect(stopped).to eq("Stopped: judge_section failed with ProviderError::TimeoutError, which isn't the reply's own failure")
      expect(tallies.sole.sections).to eq(0)
      expect(prompts.count("retry_section")).to eq(1)
    end
  end

  it "writes no day, response, usage row or suggested concept, inside a read-only transaction" do
    allow(ReviewBaselineExport).to receive(:read_only).and_call_original

    expect { measure.call }.not_to change { [ DailyExercise.count, DailyResponse.count, ApiUsage.count, SuggestedConcept.count ] }
    expect(ReviewBaselineExport).to have_received(:read_only).at_least(:once)
    expect(usage.size).to eq(4)
  end

  it "reports counts per kind and never a key, an option or a step's text" do
    run = measure(count: 1, kinds: described_class.kinds)
    report = run.report(run.call.first).join("\n")

    expect(report).to include("=== pattern: 1 sections · 2 calls", "=== architecture: 1 sections · 2 calls",
                              "kept first try 1", "parts_unusable 0, parts_unexpected 0", "keep 1, edit 0, reject 0",
                              "answer_scaffold sent 0 of 1", "3 steps 1", "synthesis 1 of 1", "retry_section median")
    texts = fixture["parts"].flat_map { |part| [ part["prompt"], part["best_option"], part["why"], *part["other_options"] ] }.compact
    texts.each { |text| expect(report).not_to include(text) }
  end

  describe "with a spend cap" do
    let(:capped) { described_class.service("sk-ant-test", usage, recorder, cap: SpendCap.new(0.10, out)) }

    it "stops before a section whose worst case could pass it, with no call made" do
      tallies, stopped = measure(with: capped).call

      expect(prompts).to be_empty
      expect(tallies.sole.sections).to eq(0)
      expect(stopped).to match(/next section could cost up to \$\d+\.\d\d.*\$0\.10 cap/)
    end
  end
end
