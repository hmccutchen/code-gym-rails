# Design notes: docs/code-notes/script/guided_steps_measure.md
require_relative "key_sample_drafts"
require_relative "design_comparison_replay"

class GuidedStepsMeasure
  COUNTS = { default: 10, most: 30 }.freeze
  GUIDED = ExerciseSection::SupportModes::GUIDED
  SUPPORTS = ExerciseSection::SupportModes::MODES
  OUTCOMES = [ "kept first try", "kept after retry", "kept unjudged", "dropped", "first draft refused", "first draft failed" ].freeze
  KEPT = OUTCOMES.first(3).freeze
  PURPOSES = %w[retry_section judge_section].freeze
  Stopped = Class.new(StandardError)

  def self.guided = ExerciseSection.all.select { |kind| kind.singleton_class.include?(ExerciseSection::GuidedSteps::Kind) }

  def self.kinds(keys = nil)
    return unoffered if keys.nil?

    keys.map do |key|
      guided.find { |kind| kind.key == key } or raise ArgumentError, "#{key} has no Guided steps to measure: #{guided.map(&:key).join(', ')}"
    end
  end

  def self.review_type(key, kinds)
    return if key.nil?
    raise ArgumentError, "--review-type needs code_review alone in --kinds" unless kinds == [ ExerciseSection::CodeReview ]

    stepped = ExerciseSection::CodeReview.standing_variants.map(&:key)
    stepped.include?(key) ? key : raise(ArgumentError, "#{key} has no Guided steps to measure: #{stepped.join(', ')}")
  end

  def self.support(mode)
    return GUIDED if mode.nil?

    SUPPORTS.include?(mode) ? mode : raise(ArgumentError, "--support must be #{SUPPORTS.join(' or ')}")
  end

  def self.unoffered
    guided.reject { |kind| offers_guided?(kind) }.presence or
      raise ArgumentError, "Every kind with Guided steps already offers it; name kinds with --kinds: #{guided.map(&:key).join(', ')}"
  end

  def self.offers_guided?(kind)
    return kind.support_mode?(GUIDED) if kind.support_choice_apart?

    kind.support_variants.any? { |variant| variant.mode == GUIDED && (kind.addition_variant(variant.key) || kind.standing_variant(variant.key)) }
  end

  def self.outcome_name(outcome, shipped)
    return "first draft failed" if outcome.nil?
    return "first draft refused" if outcome[:unusable]
    return "dropped" if outcome[:dropped] || shipped.nil?
    return "kept unjudged" if outcome[:fallback]

    outcome[:retries].to_i.zero? ? "kept first try" : "kept after retry"
  end

  def self.reply_own_failure?(error) = DesignComparisonReplay::OWN_FAILURES.include?(AiService.judge_fallback_reason(error))

  # The run's provider: KeySampleDrafts' billed, capped service, with each draft, refusal, verdict and call noted in the tally.
  def self.service(api_key, usage, recorder, cap: nil, model: nil)
    Class.new(KeySampleDrafts.service_class(usage, cap: cap, provider: KeySampleDrafts.provider_for(api_key, model), model: model)) do
      define_method(:generate_problem_set) do |*args, **options, &reader|
        super(*args, **options) do |reply|
          recorder.tally&.draft(reply)
          reader ? reader.call(reply) : reply
        end
      end
      define_method(:retry_section) do |*args, **options|
        super(*args, **options)
      rescue ProviderError::InvalidResponseError, ProviderError::RefusalError => e
        recorder.tally&.refusal(GuidedStepsMeasure.refusal_code(e), GuidedStepsMeasure.boundary_message(e), failure: GuidedStepsMeasure.failure(e))
        raise
      end
      define_method(:judge_section) do |user, kind, section, **options|
        recorder.tally&.judging(section)
        super(user, kind, section, **options).tap { |verdict| recorder.tally&.verdict(verdict) }
      rescue JudgeVerdict::Invalid, ProviderError => e
        recorder.tally&.judge_failed(AiService.judge_fallback_reason(e), e.message)
        raise
      end
      define_method(:parse_json_object) do |text, subject:, **options|
        super(text, subject: subject, **options).tap { |raw| recorder.tally&.judge_reply(raw) if subject.end_with?(" verdict") }
      end
      define_method(:call_and_log) do |user, request, **options|
        @call_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        super(user, request, **options)
      rescue ProviderError, *AiService::INFRASTRUCTURE_ERRORS => e
        raise if GuidedStepsMeasure.reply_own_failure?(e)

        raise Stopped, "#{request.purpose} failed with #{e.class}, which isn't the reply's own failure"
      end
      define_method(:log_usage) do |user, result, purpose:|
        super(user, result, purpose: purpose)
        recorder.tally&.call_time(purpose, Process.clock_gettime(Process::CLOCK_MONOTONIC) - @call_started)
      end
      private :retry_section, :call_and_log, :log_usage, :parse_json_object
    end.new(api_key)
  end

  def self.refusal_code(error)
    return error.code || "unnamed" if error.is_a?(ProviderError::UnusableSectionError)

    AiService.failure_code_for(error)
  end

  def self.boundary_message(error) = (error.message if error.is_a?(ProviderError::UnusableSectionError))

  def self.failure(error) = (error.failure if error.is_a?(ProviderError::UnusableSectionError))

  Recorder = Struct.new(:tally)

  attr_reader :tallies

  def initialize(kinds:, language:, count:, service:, recorder:, usage:, out:, review_type: nil, support: GUIDED)
    raise ArgumentError, "--count must be 1 to #{COUNTS[:most]}" unless count.between?(1, COUNTS[:most])

    @kinds    = kinds
    @support  = self.class.support(support)
    @review_type = review_type
    @language = language
    @count    = count
    @service  = service
    @recorder = recorder
    @usage    = usage
    @out      = out
    @tallies  = []
  end

  def plan
    @out.puts "=== measure_guided_steps plan: #{measured}, #{@language} · #{@count} #{@support == GUIDED ? 'Guided' : @support} sections each · " \
              "no provider call made ==="
    @kinds.each do |kind|
      plan = draft_for(kind, rung_for(0)).plan
      retries = plan.judge_retries(kind)
      @out.puts "#{kind.key}: #{@count} sections, each a draft and its judge plus up to #{retries} judged " \
                "#{retries == 1 ? 'retry' : 'retries'}#{edit_check_note(kind, plan)}: at most #{@count * calls_per_section(kind, plan)} calls, " \
                "before the client's own retries"
      @out.puts "  bound, with every call at its output cap and no caching: $#{format('%.2f', @count * section_bound(kind))}"
    end
    @out.puts "total bound: $#{format('%.2f', output_cap_cost)}"
  end

  def output_cap_cost = @kinds.sum { |kind| @count * section_bound(kind) }

  def run(path = nil)
    stopped = call(path)
  rescue Exception => e
    stopped = "Stopped: #{e.class}"
    raise
  ensure
    @out.puts report(stopped)
    @out.puts "wrote #{path}" if path
  end

  def call(path = nil)
    @tallies = []
    entries = []
    write(entries, path)
    ActiveRecord::Base.while_preventing_writes do
      @kinds.each do |kind|
        @tallies << (@recorder.tally = Tally.new(kind, @usage.size))
        @count.times do |index|
          entries << measure_one(kind, index)
          write(entries, path)
        end
      end
    end
    nil
  rescue Stopped, SpendCap::Reached => e
    "Stopped: #{e.message}"
  ensure
    @recorder.tally = nil
  end

  def report(stopped = nil)
    ends = @tallies.drop(1).map(&:first_call) + [ @usage.size ]
    [ "=== measure_guided_steps: #{"#{measured}, " if @review_type || @support != GUIDED}#{@language} · #{KeySampleDrafts.cost_line(@usage)} ===",
      *@tallies.zip(ends).flat_map { |tally, last| Report.lines(tally, @usage[tally.first_call...last]) },
      *([ stopped, "the section in flight at the stop: its calls are counted above, its outcome is not" ] if stopped) ]
  end

  private

  def measured = [ @kinds.map(&:key).join(", "), @review_type, (@support unless @support == GUIDED) ].compact.join(" ")

  def rung_for(index) = KeySampleDrafts.rung_for(index)

  def concept_for(kind, index, draft)
    KeySampleDrafts.concept_for(kind, @language, index, draft.kind_rungs.fetch(kind.key), mode: draft.plan.code_review_mode)
  end

  def user_at(rung) = User.new(skill_level: rung)

  def draft_for(kind, rung)
    user = user_at(rung)
    plan = todays_plan(user, kind).with(selected_kinds: [ kind ], support_modes: { kind.key => @support })
    ForcedConceptDrafts.rung_draft(user, @language, rung, kind: kind, plan: plan)
  end

  def todays_plan(user, kind)
    return ForcedConceptDrafts.todays_plan(user, @language) unless @review_type

    plan = ForcedConceptDrafts.todays_plan(user, @language, requested_kind: kind.key, requested_variant: @review_type)
    return plan if @support != GUIDED || kind.guided_format?(plan: plan)

    raise ArgumentError, "#{@review_type} planned a format with no Guided steps"
  end

  def measure_one(kind, index)
    @service.check_section!(section_bound(kind)) if @service.capped?
    rung, started = rung_for(index), Process.clock_gettime(Process::CLOCK_MONOTONIC)
    planned = draft_for(kind, rung)
    draft, failure = first_draft(planned, kind, concept_for(kind, index, planned))
    judged = KeptOnEmpty.call(user: draft.user, draft: draft, providers: -> { read_only_provider }, finish: nil) if draft
    outcome = judged&.outcomes&.fetch(kind.key)
    section = judged&.problem_set&.dig(kind.key)
    name = @recorder.tally.section(rung, outcome, section, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, failure: failure)
    { "kind" => kind.key, "rung" => rung, "outcome" => name, "section" => section, "refusals" => @recorder.tally.take_section_refusals,
      "judge" => { "principle" => outcome&.dig(:principle), "fallback" => outcome&.dig(:fallback),
                   "passes" => @recorder.tally.take_judge_passes(dropped: section.nil?) } }
  end

  # The first draft takes the retry route with no cause, as KeySampleDrafts does; a refused one still gets the judged retries, to count what they would save.
  def first_draft(draft, kind, concept)
    section = ReviewBaselineExport.read_only { @service.send(:retry_section, draft, kind, concept) }
    [ draft.with(problem_set: { kind.key => section }), nil ]
  rescue ProviderError::UnusableSectionError => e
    [ draft.with(unusable_sections: [ ProblemSetIngest::Unusable.new(key: kind.key, concept: concept, reason: e.message, code: e.code,
                                                                                failure: e.failure) ]), nil ]
  rescue ProviderError::InvalidResponseError, ProviderError::RefusalError => e
    [ nil, AiService.failure_code_for(e) ]
  end

  def write(entries, path)
    File.write(path, JSON.pretty_generate("sections" => entries)) if path
  end

  def read_only_provider
    provider = @service.send(:judged_generation_provider)
    provider.with(judge_section: read_only(provider.judge_section), retry_section: read_only(provider.retry_section))
  end

  def read_only(call) = ->(*args, **options) { ReviewBaselineExport.read_only { call.call(*args, **options) } }

  def calls_per_section(kind, plan) = (1 + plan.judge_retries(kind)) * 2 + edit_checks(kind, plan)

  # JudgedGeneration#admit_variant judges an edited variant section again, at most once a run (#reserve_edit_check).
  def edit_checks(kind, plan) = kind.ingest_variant?(mode: plan.code_review_mode) ? 1 : 0

  def edit_check_note(kind, plan) = (" and one judge of an edit" if edit_checks(kind, plan).positive?)

  def section_bound(kind)
    @section_bounds ||= {}
    @section_bounds[kind.key] ||= KindDifficulty::LEVELS.map do |rung|
      draft = draft_for(kind, rung)
      system, prompt = retry_prompt(draft, kind, concept_for(kind, 0, draft))
      judge = SectionJudgePrompt.generate(kind: kind, section: fake_section(kind, draft.plan, system, prompt), rung: rung, locked: true)
      judge_cost = purpose_bound(PURPOSES.last, [ judge[:system], judge[:prompt], judge[:response_schema].to_json ].sum(&:size))
      ((1 + draft.plan.judge_retries(kind)) * (purpose_bound("retry_section", system.size + prompt.size) + judge_cost)) +
        (edit_checks(kind, draft.plan) * judge_cost)
    end.max
  end

  def retry_prompt(draft, kind, concept)
    measuring = Class.new(@service.class) do
      define_method(:generate_problem_set) do |_user, _purpose, language, prompt, **|
        throw :retry_prompt, [ build_system_prompt(language), prompt ]
      end
    end.new(KeySampleDrafts::PLAN_ONLY_KEY)
    catch(:retry_prompt) { measuring.send(:retry_section, draft, kind, concept) }
  end

  def fake_section(kind, plan, system, prompt)
    text = FakeService.new("plan-only").send(:call, AiService.request_for("retry_section", system: system, prompt: prompt))[:text]
    section = JSON.parse(text).fetch(kind.key)
    kind.stamp_ingest_variant!(section) if kind.ingest_variant?(mode: plan.code_review_mode)
    kind.arrange!(section, support_mode: @support)
    section.merge("support_mode" => @support)
  end

  def purpose_bound(purpose, input_chars)
    @service.spend_bound(purpose, input_chars, CallProfiles.fetch(purpose)[:max_tokens])
  end

  # Measure only the public judge and its retries, counting an empty result as a drop.
  class KeptOnEmpty < JudgedGeneration
    private

    def check_references(*) = nil

    def reject_empty_day!(*) = nil
  end

  class Tally
    attr_reader :kind, :sections, :outcomes, :by_rung, :saved_by_retry, :first_draft_failures, :judge_failures, :refusals, :drafts,
                :scaffolds, :verdicts, :issue_types, :principles, :step_counts, :choice_steps, :written_steps, :synthesis,
                :section_seconds, :call_seconds, :first_call, :refusal_messages

    def initialize(kind, first_call)
      @kind = kind
      @first_call = first_call
      @lock = Mutex.new
      @sections = @saved_by_retry = @drafts = @scaffolds = @choice_steps = @written_steps = @synthesis = 0
      @outcomes, @first_draft_failures, @judge_failures, @refusals, @verdicts, @issue_types, @principles, @step_counts, @refusal_messages =
        Array.new(9) { Hash.new(0) }
      @section_refusals = []
      @judge_passes = []
      @last_draft = nil
      @by_rung = Hash.new { |hash, rung| hash[rung] = Hash.new(0) }
      @section_seconds = []
      @call_seconds = Hash.new { |hash, purpose| hash[purpose] = [] }
    end

    def draft(reply)
      section = reply.is_a?(Hash) ? reply[@kind.key] : nil
      @lock.synchronize do
        @drafts += 1
        @scaffolds += 1 if section.is_a?(Hash) && section.key?(ExerciseSection::GuidedSteps::SCAFFOLD_FIELD)
        @last_draft = section.deep_dup if section.is_a?(Hash)
      end
    end

    def refusal(code, message = nil, failure: nil)
      short = code.delete_prefix("#{@kind.key}.")
      @lock.synchronize do
        @refusals[short] += 1
        next unless message

        @refusal_messages["#{short}: #{message}"] += 1
        @section_refusals << { "code" => short, "message" => message, "failure" => failure, "draft" => @last_draft }
        @last_draft = nil
      end
    end

    def take_section_refusals
      @lock.synchronize do
        taken = @section_refusals
        @section_refusals = []
        taken
      end
    end

    def judging(section) = @lock.synchronize { @judge_passes << { "section" => section.deep_dup } }

    def judge_reply(raw) = @lock.synchronize { @judge_passes.last&.store("reply", raw.deep_dup) }

    def judge_failed(reason, detail) = @lock.synchronize { @judge_passes.last&.merge!("fallback" => reason, "detail" => detail) }

    def take_judge_passes(dropped:)
      @lock.synchronize do
        taken = @judge_passes
        @judge_passes = []
        dropped ? taken : taken.map { |pass| pass.except("section") }
      end
    end

    def verdict(verdict)
      @lock.synchronize do
        @judge_passes.last&.merge!("status" => verdict.status.to_s, "principle" => verdict.principle)
        @verdicts[verdict.status.to_s] += 1
        verdict.issues.each { |issue| @issue_types[issue[:type].to_s] += 1 }
        @principles[verdict.principle.to_s] += 1 if verdict.reject? && verdict.principle
      end
    end

    def call_time(purpose, seconds) = @lock.synchronize { @call_seconds[purpose] << seconds }

    def section(rung, outcome, shipped, seconds, failure: nil)
      name = GuidedStepsMeasure.outcome_name(outcome, shipped)
      count_outcome(name, rung, outcome, shipped, failure)
      @section_seconds << seconds
      count_steps(shipped) if KEPT.include?(name)
      name
    end

    def kept = KEPT.sum { |name| @outcomes[name] }

    def kept_rate_sections = @sections - @outcomes["first draft refused"]

    private

    def count_outcome(name, rung, outcome, shipped, failure)
      @sections += 1
      @outcomes[name] += 1
      @by_rung[rung][name] += 1
      @first_draft_failures[failure] += 1 if failure
      @judge_failures[outcome[:fallback]] += 1 if outcome&.dig(:fallback)
      @saved_by_retry += 1 if name == "first draft refused" && !outcome[:dropped] && shipped
    end

    def count_steps(section)
      steps = ExerciseSection::GuidedSteps.read(section)
      return if steps.empty?

      asked = steps.reject { |step| step.id == ExerciseSection::GuidedSteps::SYNTHESIS_ID }
      @synthesis += 1 if asked.size < steps.size
      @step_counts[asked.size] += 1
      @choice_steps += asked.count(&:choice?)
      @written_steps += asked.count { |step| !step.choice? }
    end
  end

  module Report
    def self.lines(tally, usage)
      boundary_codes = tally.kind.refusal_codes
      [ "=== #{tally.kind.key}: #{tally.sections} sections · #{KeySampleDrafts.cost_line(usage)} ===",
        "outcomes: #{counts(tally.outcomes, always: OUTCOMES)}",
        "kept #{tally.kept} of #{tally.kept_rate_sections} (a first draft refused at the boundary is left out)",
        "by rung: #{by_rung(tally)}",
        "first draft refused #{tally.outcomes['first draft refused']}, of which a judged retry would have saved #{tally.saved_by_retry} · " \
        "first draft failed by code: #{counts(tally.first_draft_failures)}",
        "drafts received #{tally.drafts} · answer_scaffold sent #{tally.scaffolds} of #{tally.drafts}",
        "refused at the boundary: #{counts(tally.refusals.slice(*boundary_codes))} · " \
        "other draft failures: #{counts(tally.refusals.except(*boundary_codes))}",
        "boundary messages: #{tally.refusal_messages.map { |message, count| "#{message} (#{count})" }.join('; ').presence || 'none'}",
        "judge verdicts: #{counts(tally.verdicts, always: JudgeVerdict::STATUSES)} · judge failed: #{counts(tally.judge_failures)}",
        "  issue types: #{counts(tally.issue_types)} · reject principles: #{counts(tally.principles)}",
        "kept sections' steps: #{counts(tally.step_counts.transform_keys { |size| "#{size} steps" })} · choice #{tally.choice_steps}, " \
        "written #{tally.written_steps} · synthesis #{tally.synthesis} of #{tally.kept}",
        "latency: #{timing('section', tally.section_seconds)} · " \
        "#{tally.call_seconds.map { |purpose, seconds| timing(purpose, seconds) }.join(' · ').presence || 'no calls'}" ]
    end

    def self.by_rung(tally)
      rungs = KindDifficulty::LEVELS.select { |rung| tally.by_rung.key?(rung) }
      rungs.empty? ? "none" : rungs.map { |rung| "#{rung}: #{counts(tally.by_rung[rung])}" }.join(" · ")
    end

    def self.counts(counts, always: [])
      merged = always.index_with { 0 }.merge(counts.select { |_, count| count.positive? })
      merged.empty? ? "none" : merged.map { |label, count| "#{label} #{count}" }.join(", ")
    end

    def self.timing(label, seconds)
      return "#{label} none" if seconds.empty?

      sorted = seconds.sort
      "#{label} median #{format('%.1f', median(sorted))}s, max #{format('%.1f', sorted.last)}s"
    end

    def self.median(sorted)
      middle = sorted.size / 2
      sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0
    end
  end
end
