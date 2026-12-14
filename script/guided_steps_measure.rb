# Design notes: docs/code-notes/script/guided_steps_measure.md
require_relative "key_sample_drafts"

class GuidedStepsMeasure
  COUNTS = { default: 10, most: 30 }.freeze
  GUIDED = ExerciseSection::SupportModes::GUIDED
  STEP_FIELD = ExerciseSection::GuidedSteps::FIELD
  Stopped = Class.new(StandardError)

  def self.kinds(keys = nil)
    guided = ExerciseSection.all.select { |kind| kind.singleton_class.include?(ExerciseSection::GuidedSteps::Kind) } -
             [ ExerciseSection::SystemDesign ]
    return guided if keys.nil?

    keys.map { |key| guided.find { |kind| kind.key == key } or raise ArgumentError, "#{key} isn't measured: #{guided.map(&:key).join(', ')}" }
  end

  # The run's provider: KeySampleDrafts' billed, capped service, with each draft, refusal, verdict and call noted in the tally.
  def self.service(api_key, usage, recorder, cap: nil)
    Class.new(KeySampleDrafts.service_class(usage, cap: cap)) do
      define_method(:generate_problem_set) do |*args, **options|
        super(*args, **options).tap { |reply| recorder.tally&.draft(reply) }
      end
      define_method(:retry_section) do |*args, **options|
        super(*args, **options)
      rescue ProviderError::InvalidResponseError => e
        recorder.tally&.refusal(GuidedStepsMeasure.refusal_code(e))
        raise
      end
      define_method(:judge_section) do |*args, **options|
        super(*args, **options).tap { |verdict| recorder.tally&.verdict(verdict) }
      rescue JudgeVerdict::Invalid
        recorder.tally&.judge_unreadable
        raise
      end
      define_method(:call_and_log) do |user, request, **options|
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        super(user, request, **options).tap do
          recorder.tally&.call_time(request.purpose, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
        end
      rescue ProviderError::InvalidResponseError
        raise
      rescue ProviderError, *AiService::INFRASTRUCTURE_ERRORS => e
        raise Stopped, "#{request.purpose} failed with #{e.class}, which isn't the reply's own failure"
      end
      private :retry_section, :call_and_log
    end.new(api_key)
  end

  def self.refusal_code(error)
    return error.code || "unnamed" if error.is_a?(ProviderError::UnusableSectionError)

    AiService.failure_code_for(error)
  end

  Recorder = Struct.new(:tally)

  def initialize(kinds:, language:, count:, service:, recorder:, usage:, out:)
    raise ArgumentError, "--count must be 1 to #{COUNTS[:most]}" unless count.between?(1, COUNTS[:most])

    @kinds    = kinds
    @language = language
    @count    = count
    @service  = service
    @recorder = recorder
    @usage    = usage
    @out      = out
    @user     = User.new(skill_level: KindDifficulty::LEVELS.last)
  end

  def plan
    @out.puts "=== measure_guided_steps plan: #{@kinds.map(&:key).join(', ')}, #{@language} · #{@count} Guided sections each · " \
              "no provider call made ==="
    @kinds.each do |kind|
      retries = draft_for(kind, rung_for(0)).plan.judge_retries(kind)
      @out.puts "#{kind.key}: #{@count} sections, each a draft and its judge plus up to #{retries} judged " \
                "#{retries == 1 ? 'retry' : 'retries'}: at most #{@count * (1 + retries) * 2} calls, before the client's own retries"
      @out.puts "  bound, with every call at its output cap and no caching: $#{format('%.2f', @count * section_bound(kind))}"
    end
    @out.puts "total bound: $#{format('%.2f', output_cap_cost)}"
  end

  def output_cap_cost = @kinds.sum { |kind| @count * section_bound(kind) }

  def call(path = nil)
    tallies, kept = [], []
    ActiveRecord::Base.while_preventing_writes do
      @kinds.each do |kind|
        tallies << (@recorder.tally = Tally.new(kind.key, @usage.size))
        @count.times do |index|
          kept << measure_one(kind, index)
          write(kept, path)
        end
      end
    end
    [ tallies, nil ]
  rescue Stopped, SpendCap::Reached => e
    [ tallies, "Stopped: #{e.message}" ]
  ensure
    @recorder.tally = nil
  end

  def report(tallies)
    ends = tallies.drop(1).map(&:first_call) + [ @usage.size ]
    tallies.zip(ends).flat_map { |tally, last| Report.lines(tally, @usage[tally.first_call...last]) }
  end

  private

  def rung_for(index) = KindDifficulty::LEVELS[index % KindDifficulty::LEVELS.size]

  # Offset once per pass through the rungs, so every concept meets every rung.
  def concept_for(kind, index, rung)
    concepts = ConceptVocabulary.selectable_for_section(kind.key, @language, mode: nil, rung: rung) - [ "other" ]
    concepts[(index + (index / KindDifficulty::LEVELS.size)) % concepts.size]
  end

  def draft_for(kind, rung)
    plan = ForcedConceptDrafts.todays_plan(@user, @language).with(selected_kinds: [ kind ], support_modes: { kind.key => GUIDED })
    ForcedConceptDrafts.rung_draft(@user, @language, rung, kind: kind, plan: plan)
  end

  def measure_one(kind, index)
    @service.check_section!(section_bound(kind)) if @service.capped?
    rung, started = rung_for(index), Process.clock_gettime(Process::CLOCK_MONOTONIC)
    draft = first_draft(kind, rung, concept_for(kind, index, rung))
    judged = KeptOnEmpty.call(user: @user, draft: draft, providers: -> { read_only_provider }, finish: nil) if draft
    outcome = judged&.outcomes&.fetch(kind.key)
    section = judged&.problem_set&.dig(kind.key)
    @recorder.tally.section(outcome, section, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
    { "kind" => kind.key, "rung" => rung, "outcome" => outcome&.slice(:status, :retries, :dropped)&.transform_values(&:to_s), "section" => section }
  end

  # The first draft takes the retry route with no cause, as KeySampleDrafts does; a refusal reaches the judged loop as ExerciseDraft.call hands one in.
  def first_draft(kind, rung, concept)
    draft = draft_for(kind, rung)
    section = ReviewBaselineExport.read_only { @service.send(:retry_section, draft, kind, concept) }
    draft.with(problem_set: { kind.key => section })
  rescue ProviderError::UnusableSectionError => e
    draft.with(unusable_sections: [ ProblemSetIngest::Unusable.new(key: kind.key, concept: concept, reason: e.message, code: e.code) ])
  rescue ProviderError::InvalidResponseError
    nil
  end

  def write(kept, path)
    File.write(path, JSON.pretty_generate("sections" => kept.compact)) if path
  end

  def read_only_provider
    provider = @service.send(:judged_generation_provider)
    provider.with(judge_section: read_only(provider.judge_section), retry_section: read_only(provider.retry_section))
  end

  def read_only(call) = ->(*args, **options) { ReviewBaselineExport.read_only { call.call(*args, **options) } }

  def section_bound(kind)
    @section_bounds ||= {}
    @section_bounds[kind.key] ||= KindDifficulty::LEVELS.map do |rung|
      draft = draft_for(kind, rung)
      system, prompt = retry_prompt(draft, kind, concept_for(kind, 0, rung))
      judge = SectionJudgePrompt.generate(kind: kind, section: fake_section(kind, system, prompt), rung: rung, locked: true)
      (1 + draft.plan.judge_retries(kind)) *
        (purpose_bound("retry_section", system.size + prompt.size) +
         purpose_bound("judge_section", [ judge[:system], judge[:prompt], judge[:response_schema].to_json ].sum(&:size)))
    end.max
  end

  def retry_prompt(draft, kind, concept)
    measuring = Class.new(@service.class) do
      define_method(:generate_problem_set) do |_user, _purpose, language, prompt, **|
        throw :retry_prompt, [ build_system_prompt(language), prompt ]
      end
    end.new("plan-only")
    catch(:retry_prompt) { measuring.send(:retry_section, draft, kind, concept) }
  end

  def fake_section(kind, system, prompt)
    text = FakeService.new("plan-only").send(:call, AiService.request_for("retry_section", system: system, prompt: prompt))[:text]
    JSON.parse(text).fetch(kind.key).merge("support_mode" => GUIDED)
  end

  def purpose_bound(purpose, input_chars)
    KeySampleDrafts.bound(@service.model_for(purpose), input_chars, CallProfiles.fetch(purpose)[:max_tokens] || ClaudeService::MAX_TOKENS)
  end

  # Production's judged loop, but a dropped only section is counted here instead of ending the run.
  class KeptOnEmpty < JudgedGeneration
    private

    def reject_empty_day!(*) = nil
  end

  class Tally
    attr_reader :kind_key, :sections, :kept_first, :kept_after_retry, :kept_unjudged, :dropped, :refusals, :drafts, :scaffolds,
                :verdicts, :issue_types, :principles, :unreadable_verdicts, :step_counts, :choice_steps, :written_steps,
                :synthesis, :section_seconds, :call_seconds, :first_call

    def initialize(kind_key, first_call)
      @kind_key = kind_key
      @first_call = first_call
      @lock = Mutex.new
      @sections = @kept_first = @kept_after_retry = @kept_unjudged = @dropped = 0
      @drafts = @scaffolds = @unreadable_verdicts = @choice_steps = @written_steps = @synthesis = 0
      @refusals, @verdicts, @issue_types, @principles, @step_counts = Array.new(5) { Hash.new(0) }
      @section_seconds = []
      @call_seconds = Hash.new { |hash, purpose| hash[purpose] = [] }
    end

    def draft(reply)
      section = reply.is_a?(Hash) ? reply[@kind_key] : nil
      @lock.synchronize do
        @drafts += 1
        @scaffolds += 1 if section.is_a?(Hash) && section.key?(ExerciseSection::GuidedSteps::SCAFFOLD_FIELD)
      end
    end

    def refusal(code) = @lock.synchronize { @refusals[code.delete_prefix("#{@kind_key}.")] += 1 }

    def verdict(verdict)
      @lock.synchronize do
        @verdicts[verdict.status.to_s] += 1
        verdict.issues.each { |issue| @issue_types[issue[:type].to_s] += 1 }
        @principles[verdict.principle.to_s] += 1 if verdict.reject? && verdict.principle
      end
    end

    def judge_unreadable = @lock.synchronize { @unreadable_verdicts += 1 }

    def call_time(purpose, seconds) = @lock.synchronize { @call_seconds[purpose] << seconds }

    def section(outcome, shipped, seconds)
      @sections += 1
      @section_seconds << seconds
      return @dropped += 1 if outcome.nil? || outcome[:dropped] || shipped.nil?

      count_kept(outcome)
      count_steps(shipped)
    end

    def kept = @kept_first + @kept_after_retry + @kept_unjudged

    private

    def count_kept(outcome)
      if outcome[:fallback] then @kept_unjudged += 1
      elsif outcome[:retries].to_i.zero? && !outcome[:unusable] then @kept_first += 1
      else @kept_after_retry += 1
      end
    end

    def count_steps(section)
      steps = Array(section[STEP_FIELD]).select { |part| part.is_a?(Hash) }
      asked = steps.reject { |part| part["id"] == ExerciseSection::GuidedSteps::SYNTHESIS_ID }
      @synthesis += 1 if asked.size < steps.size
      @step_counts[asked.size] += 1
      @choice_steps += asked.count { |part| part["options"].present? }
      @written_steps += asked.count { |part| part["options"].blank? }
    end
  end

  module Report
    def self.lines(tally, usage)
      [ "=== #{tally.kind_key}: #{tally.sections} sections · #{KeySampleDrafts.cost_line(usage)} ===",
        "kept first try #{tally.kept_first} · kept after retry #{tally.kept_after_retry} · kept unjudged (judge failed) " \
        "#{tally.kept_unjudged} · dropped #{tally.dropped}",
        "drafts received #{tally.drafts} · answer_scaffold sent #{tally.scaffolds} of #{tally.drafts}",
        "refused at the boundary: #{counts(tally.refusals, always: %w[parts_unusable parts_unexpected])}",
        "judge verdicts: #{counts(tally.verdicts, always: %w[keep edit reject])} · unreadable #{tally.unreadable_verdicts}",
        "  issue types: #{counts(tally.issue_types)} · reject principles: #{counts(tally.principles)}",
        "kept sections' steps: #{counts(tally.step_counts.transform_keys { |size| "#{size} steps" })} · choice #{tally.choice_steps}, " \
        "written #{tally.written_steps} · synthesis #{tally.synthesis} of #{tally.kept}",
        "latency: #{timing('section', tally.section_seconds)} · " \
        "#{tally.call_seconds.map { |purpose, seconds| timing(purpose, seconds) }.join(' · ').presence || 'no calls'}" ]
    end

    def self.counts(counts, always: [])
      merged = always.index_with { 0 }.merge(counts)
      merged.empty? ? "none" : merged.map { |label, count| "#{label} #{count}" }.join(", ")
    end

    def self.timing(label, seconds)
      return "#{label} none" if seconds.empty?

      sorted = seconds.sort
      "#{label} median #{format('%.1f', sorted[sorted.size / 2])}s, max #{format('%.1f', sorted.last)}s"
    end
  end
end
