# Design notes: docs/code-notes/script/key_sample_drafts.md
require_relative "key_sheet_export"
require_relative "forced_concept_drafts"
require_relative "key_triage"
require_relative "spend_cap"
require_relative "in_memory_usage"

class KeySampleDrafts
  KINDS = [ ExerciseSection::SecurityReview, ExerciseSection::PlanReview, ExerciseSection::PseudocodeToCode ].freeze
  TRIAGE_KIND = ExerciseSection::CodeReview
  COUNTS = { drafts: { default: 6, most: 10 }, triage: { default: 30, most: 30 } }.freeze
  ATTEMPTS_PER_SECTION = 2
  CHARS_PER_TOKEN = 3
  RESCUED = [ ProviderError, SetupError, JudgeVerdict::Invalid, *AiService::INFRASTRUCTURE_ERRORS ].freeze

  OPENAI_MODELS = {
    "gpt-6.2-sol" => { max_output: 128_000, source: "unconfirmed third-party list price",
                       price: AiService::Price.new(input: 2, output: 10, cache_write: 2.5, cache_read: 0.1, checked_on: Date.new(2026, 12, 19)) }
  }.freeze
  PLAN_ONLY_KEY = "plan-only".freeze
  KEY_VARIABLES = { ClaudeService => "ANTHROPIC_API_KEY", OpenaiService => "OPENAI_API_KEY" }.freeze

  Tally = Struct.new(:entries, :rejected, :keyless, :failed, :stopped)

  def self.service(api_key, usage, solver_model: KeyTriage::DEFAULT_SOLVER_MODEL, cap: nil)
    service_class(usage, solver_model: solver_model, cap: cap).new(api_key)
  end

  MODELS = {
    ClaudeService => ClaudeService::PRICE_PER_MILLION.transform_values { |price| { price: price, max_output: ClaudeService::MAX_TOKENS, source: "the app's price" } },
    OpenaiService => OPENAI_MODELS
  }.freeze

  def self.models(provider) = MODELS.fetch(provider) { raise ArgumentError, "Measure with an Anthropic or OpenAI key" }

  def self.model_provider(model)
    MODELS.find { |_provider, priced| priced.key?(model) }&.first or
      raise ArgumentError, "#{model} has no price, so a call on it has no spend bound"
  end

  def self.provider_for(api_key, model = nil)
    key_provider = AiProvider.find(AiProvider.detect(api_key).to_s)
    if !key_provider && api_key != PLAN_ONLY_KEY
      raise ArgumentError, "The key in #{key_variables(model).join(' or ')} isn't a key any provider recognizes; check it for stray spaces"
    end
    provider = model ? model_provider(model) : (key_provider || ClaudeService)
    models(provider)
    if key_provider && key_provider != provider
      raise ArgumentError, "#{model} runs on #{provider.provider_key}; set #{KEY_VARIABLES.fetch(provider)} for it"
    end

    provider
  end

  def self.key_variables(model) = model ? [ KEY_VARIABLES.fetch(model_provider(model)) ] : KEY_VARIABLES.values

  def self.key_from(env, model) = key_variables(model).lazy.filter_map { |name| env[name].presence }.first

  def self.service_class(usage, solver_model: KeyTriage::DEFAULT_SOLVER_MODEL, cap: nil, provider: ClaudeService, model: nil)
    unless KeyTriage::SOLVER_MODELS.include?(solver_model)
      raise ArgumentError, "#{solver_model} isn't a solver model: #{KeyTriage::SOLVER_MODELS.join(', ')}"
    end
    raise ArgumentError, "#{model} has no #{provider.provider_key} price in this script" if model && !models(provider).key?(model)

    solver_route = { model: solver_model, effort: KeyTriage::SOLVER_EFFORT }
    logged = InMemoryUsage.provider(provider, usage) do |result, purpose|
      call = { purpose: purpose, tokens_in: result[:input_tokens].to_i, tokens_out: result[:output_tokens].to_i,
               cache_read: result[:cache_read_tokens].to_i, cache_write: result[:cache_write_tokens].to_i }
      cost = result[:tokens_unknown] ? @call_bound : KeySampleDrafts.call_cost(call, routed_model(purpose), provider: provider)
      call.merge(cost: cost).tap do |entry|
        cap&.record(entry[:cost].to_f, result[:tokens_unknown] ? KeySampleDrafts.worst_case_label(purpose, result) : purpose)
      end
    end
    Class.new(logged) do
      define_method(:call_and_log) do |user, request, **options|
        @call_bound = KeySampleDrafts.request_bound(request, route_for(request.purpose), provider: provider)
        cap&.check!(@call_bound)
        super(user, request, **options)
      end
      define_method(:capped?) { !cap.nil? }
      define_method(:check_section!) { |bound| cap&.check!(bound, what: "section") }
      define_method(:route_for) do |purpose|
        next solver_route if purpose == KeyTriage::PURPOSE

        model ? super(purpose).merge(model: model) : super(purpose)
      end
      define_method(:spend_bound) do |purpose, input_chars, max_tokens|
        KeySampleDrafts.route_bound(route_for(purpose), input_chars, max_tokens, provider: provider)
      end
      define_method(:check_routes!) do |purposes|
        purposes.each do |purpose|
          name = route_for(purpose)[:model]
          raise ArgumentError, "#{name} has no price in this script, so #{purpose} has no spend bound" unless KeySampleDrafts.models(provider).key?(name)

          request_body(AiService.request_for(purpose, system: "", prompt: ""))
        rescue ProviderError::UnsupportedRouteError => e
          raise ArgumentError, "#{name} can't run #{purpose}: #{e.message}"
        end
        nil
      end
      define_method(:rates_lines) do |purposes|
        purposes.map { |purpose| route_for(purpose)[:model] }.uniq.map { |name| KeySampleDrafts.rates_line(provider, name) }
      end
      define_method(:solve_section) do |user, kind, section|
        result = call_and_log(user, AiService::Request.build(purpose: KeyTriage::PURPOSE, **KeyTriage.solve_prompt(kind, section)))
        KeyTriage.reply(parse_json_object(result[:text], subject: "#{kind.key} solve", log_raw: false))
      end
      private :route_for, :call_and_log
    end
  end

  def self.worst_case_label(purpose, result)
    reason = result[:failure] == ProviderError::TimeoutError.failure_code ? "timed out" : "token counts unreadable"
    "#{purpose}, #{reason}: counted at its worst case"
  end

  def self.call_cost(call, model, provider: ClaudeService)
    price = models(provider).dig(model, :price) or return
    ((call[:tokens_in] * price.input) + (call[:tokens_out] * price.output) + (call[:cache_read] * price.cache_read) +
      (call[:cache_write] * price.cache_write)) / 1_000_000
  end

  # Three characters a token errs high for code, so the bound stays a ceiling the plan and the cap share.
  def self.bound(model, input_chars, max_tokens, provider: ClaudeService)
    cost = call_cost({ tokens_in: input_chars / CHARS_PER_TOKEN, tokens_out: max_tokens, cache_read: 0, cache_write: 0 }, model, provider: provider)
    cost or raise ArgumentError, "#{model} has no price, so a call on it has no spend bound"
    cost.to_f
  end

  def self.output_ceiling(route, max_tokens, provider: ClaudeService)
    return max_tokens + route.fetch(:reasoning_allowance, 0) if max_tokens

    models(provider).dig(route[:model], :max_output)
  end

  def self.route_bound(route, input_chars, max_tokens, provider: ClaudeService)
    bound(route[:model], input_chars, output_ceiling(route, max_tokens, provider: provider), provider: provider)
  end

  def self.request_bound(request, route, provider: ClaudeService)
    text = [ request.system, request.prompt, request.response_schema&.to_json, *request.history.map { |turn| turn[:content] } ]
    route_bound(route, text.compact.sum(&:size), request.max_tokens, provider: provider)
  end

  def self.rates_line(provider, model)
    entry = models(provider).fetch(model)
    price = entry[:price]
    "#{model}: $#{price.input.to_s('F')} in / $#{price.output.to_s('F')} out / $#{price.cache_read.to_s('F')} cached per million tokens, " \
      "uncapped output up to #{entry[:max_output]} tokens (#{entry[:source]}, checked #{price.checked_on})"
  end

  def self.refuse_production!(env = Rails.env)
    raise ArgumentError, "Run this against a local database, never in production" if env.production?
  end

  # Creates the file now, so a bad path fails before any billed call and nothing else can take it.
  def self.reserve_out_path!(path)
    parent = File.realpath(File.dirname(File.expand_path(path)))
    full   = File.join(parent, File.basename(path))
    raise ArgumentError, "Write the drafts outside the repository: #{full}" if "#{full}/".start_with?("#{Rails.root.realpath}/")

    File.open(full, File::WRONLY | File::CREAT | File::EXCL) { }
    full
  rescue Errno::ENOENT
    raise ArgumentError, "No directory for #{path}"
  rescue Errno::EEXIST
    raise ArgumentError, "#{full} already exists"
  end

  def self.rung_for(index) = KindDifficulty::LEVELS[index % KindDifficulty::LEVELS.size]

  # Shifted by one each time the concepts and rungs line up again, so every concept meets every rung within size x rungs indexes.
  def self.concept_for(kind, language, index, rung, mode: nil)
    concepts = ConceptVocabulary.selectable_for_section(kind.key, language, mode: mode, rung: rung) - [ "other" ]
    concepts[(index + (index / concepts.size.lcm(KindDifficulty::LEVELS.size))) % concepts.size]
  end

  def self.gotchas_for(language, ids)
    registry = BugHuntGotchas.for_language(language)
    return registry if ids.nil?

    ids.map { |id| registry.find { |gotcha| gotcha.id == id } or raise ArgumentError, "#{id} isn't a #{language} bug_hunt entry" }
  end

  def initialize(kind:, language:, count:, service:, out:, triage: false, bug_hunt: false, entries: nil)
    drafted = [ *KINDS, TRIAGE_KIND ]
    raise ArgumentError, "#{kind.key} isn't drafted for the key read: #{drafted.map(&:key).join(', ')}" unless drafted.include?(kind)
    raise ArgumentError, "--triage drafts #{TRIAGE_KIND.key} only" if triage && kind != TRIAGE_KIND
    raise ArgumentError, "--mode bug_hunt drafts #{TRIAGE_KIND.key} only, without --triage" if bug_hunt && (triage || kind != TRIAGE_KIND)
    raise ArgumentError, "--entries needs --mode bug_hunt" if entries && !bug_hunt

    @gotchas = (self.class.gotchas_for(language, entries) if bug_hunt)
    raise ArgumentError, "--count must be 1 to #{@gotchas.size} with --mode bug_hunt" if @gotchas && !count.between?(1, @gotchas.size)

    @triage   = triage
    @kind     = kind
    @language = language
    @count    = count
    @service  = service
    @out      = out
    @user     = User.new(skill_level: KindDifficulty::LEVELS.last)
  end

  def plan
    @out.puts "=== draft_key_samples plan: #{@kind.key}#{' (bug_hunt)' if @gotchas}, #{@language} · #{@count} sections · " \
              "no provider call made ==="
    @out.puts "entries: #{@gotchas.first(@count).map(&:id).join(', ')}" if @gotchas
    @out.puts "at most #{attempts} drafts, each judged#{', and each kept one solved' if @triage}: " \
              "at most #{(attempts * 2) + solves} calls, before the client's own retries"
    @out.puts "bound, with every call at its output cap and no caching: $#{format('%.2f', output_cap_cost)}"
  end

  def call(path)
    tally = Tally.new([], 0, 0, [], nil)
    ReviewBaselineExport.read_only do
      attempts.times do |attempt|
        break if tally.entries.size >= @count

        draft_one(attempt, tally, path)
      end
    end
    tally
  rescue SpendCap::Reached => e
    tally.stopped = "Stopped: #{e.message}"
    tally
  ensure
    write(tally, path) if tally
  end

  def summary(tally) = @triage ? KeyTriage.summary(tally.entries) : []

  def cost_line(usage) = self.class.cost_line(usage)

  def self.cost_line(usage)
    return "no calls made" if usage.empty?

    costs = usage.map { |call| call[:cost] }
    price = costs.all? ? "$#{format('%.2f', costs.sum)}" : "unpriced"
    "#{usage.size} calls · #{usage.sum { |call| call[:tokens_in] }} in / #{usage.sum { |call| call[:tokens_out] }} out · #{price}"
  end

  private

  def attempts = @count * ATTEMPTS_PER_SECTION

  def solves = @triage ? attempts : 0

  def mode_for(kept)
    return ExerciseSection::CodeReview::BugHunt::MODE if @gotchas

    KeyTriage::MODES[kept % KeyTriage::MODES.size] if @kind == TRIAGE_KIND
  end

  def gotcha_for(kept) = @gotchas&.fetch(kept)

  def rung_for(kept) = self.class.rung_for(kept)

  def concept_for(attempt, rung, mode, kept: 0)
    return gotcha_for(kept).concept if @gotchas

    self.class.concept_for(@kind, @language, attempt, rung, mode: mode)
  end

  def draft_one(attempt, tally, path)
    @service.check_section!(section_bound) if @service.capped?
    kept    = tally.entries.size
    rung    = rung_for(kept)
    mode    = mode_for(kept)
    section = @service.send(:retry_section, draft_for(rung, mode, gotcha_for(kept)), @kind, concept_for(attempt, rung, mode, kept: kept))
    return tally.keyless += 1 if PlantedKey.read(section).nil?

    verdict = @service.judge_section(@user, @kind, section, rung: rung, locked: true)
    return tally.rejected += 1 if verdict.reject?

    judged = verdict.apply(section)
    tally.entries << entry(judged, rung, verdict).merge(triage_fields(judged, mode), bug_hunt_fields(judged, kept))
    write(tally, path)
  rescue *RESCUED => e
    tally.failed << "#{e.class}: #{e.message}"
  end

  def entry(section, rung, verdict)
    KeySheetExport.entry(@kind.key, @language, section).merge("concept" => section["concept"], "rung" => rung,
                                                               "judge" => verdict.status.to_s)
  end

  def bug_hunt_fields(section, kept)
    return {} unless @gotchas

    { "registry_id" => gotcha_for(kept).id, "purpose" => section[ExerciseSection::CodeReview::BugHunt::PURPOSE_FIELD] }
  end

  def triage_fields(section, mode)
    return {} unless @triage

    solved = @service.solve_section(@user, @kind, section)
    { "code_review_mode" => mode.to_s, **KeyTriage.compare(@kind, section, solved["issue"], language: @language), "solver" => solved }
  end

  def write(tally, path)
    sections = @triage ? KeyTriage.sheet_sections(tally.entries) : tally.entries
    File.write(path, JSON.pretty_generate("sections" => sections, "summary" => summary(tally), "rejected" => tally.rejected,
                                          "keyless" => tally.keyless, "failed" => tally.failed, "stopped" => tally.stopped))
  end

  def draft_for(rung, mode, gotcha = nil)
    ForcedConceptDrafts.rung_draft(@user, @language, rung, kind: @kind, plan: plan_for(mode, gotcha))
  end

  # Toy and single-file: a RealSource excerpt needs the scenario restore JudgedGeneration does (key_sample_drafts.md).
  def plan_for(mode, gotcha)
    plan = ForcedConceptDrafts.todays_plan(@user, @language)
    mode ? plan.with(code_review_mode: mode, code_review_source: nil, code_review_files: :single, code_review_gotcha: gotcha) : plan
  end

  def output_cap_cost = attempts * section_bound

  def section_bound
    @section_bound ||= begin
      rung  = rung_for(0)
      judge = SectionJudgePrompt.generate(kind: @kind, section: FakeService::EXERCISE_PROBLEM_SET.fetch(@kind.key), rung: rung, locked: true)
      purpose_bound("retry_section", retry_input_chars(rung)) +
        purpose_bound("judge_section", chars(judge[:system], judge[:prompt], judge[:response_schema].to_json)) +
        (@triage ? purpose_bound(KeyTriage::PURPOSE, solve_input_chars) : 0)
    end
  end

  def solve_input_chars
    solve = KeyTriage.solve_prompt(@kind, FakeService::EXERCISE_PROBLEM_SET.fetch(@kind.key))
    chars(solve[:system], solve[:prompt], solve[:response_schema].to_json)
  end

  def retry_input_chars(rung)
    measuring = Class.new(@service.class) do
      define_method(:generate_problem_set) do |_user, _purpose, language, prompt, **|
        throw :retry_prompt, build_system_prompt(language) + prompt
      end
    end.new(PLAN_ONLY_KEY)
    chars(catch(:retry_prompt) do
      measuring.send(:retry_section, draft_for(rung, mode_for(0), gotcha_for(0)), @kind, concept_for(0, rung, mode_for(0)))
    end)
  end

  def chars(*texts) = texts.sum(&:size)

  def purpose_bound(purpose, input_chars)
    @service.spend_bound(purpose, input_chars, (CallProfiles.fetch(purpose)[:max_tokens] unless purpose == KeyTriage::PURPOSE))
  end
end
