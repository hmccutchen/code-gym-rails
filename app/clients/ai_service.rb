require "json"
require "timeout"
require "faraday"
require "faraday/retry"

# Design notes: docs/code-notes/app/clients/ai_service.md
class AiService
  FINISHED_STATUSES = %w[completed incomplete].freeze

  RETRY_TIMEOUT_GUARD = lambda do |env, exception|
    return false if env.request.context.to_h[:single_attempt]
    return true unless exception.is_a?(Faraday::TimeoutError)

    !env.request.context.to_h[:long_running]
  end

  # `methods: []` routes every retry decision through retry_if; a listed method is retried without consulting it.
  BASE_RETRY_OPTIONS = {
    max:                 CallProfiles::RETRY_MAX,
    interval:            0.5,
    max_interval:        CallProfiles::RETRY_MAX_INTERVAL,
    backoff_factor:      2,
    interval_randomness: 0.5,
    methods:             [],
    retry_if:            RETRY_TIMEOUT_GUARD
  }.freeze

  def self.retry_options(retry_statuses:) = BASE_RETRY_OPTIONS.merge(retry_statuses: retry_statuses).freeze

  DIFFICULTY_ASSESSMENT_GRACE_SECONDS = 5

  MAX_GENERATED_CODE_LENGTH = 8_000

  Request = Data.define(:purpose, :system, :prompt, :history, :response_schema,
                        :max_tokens, :read_timeout, :cache_system, :single_attempt, :allow_truncated) do
    def self.build(system:, prompt:, purpose: nil, **settings)
      defaults = { history: [], response_schema: nil, max_tokens: nil, read_timeout: CallProfiles::READ_TIMEOUT,
                   cache_system: false, single_attempt: false, allow_truncated: false }
      new(purpose: purpose, system: system, prompt: prompt, **defaults.merge(settings))
    end

    def worst_case_seconds = CallProfiles.call_worst_case_seconds(read_timeout: read_timeout, single_attempt: single_attempt)

    def sensitive? = false
  end

  class SensitiveRequest < Request
    def sensitive? = true
  end

  def self.request_for(purpose, system:, prompt:, history: [], response_schema: nil)
    Request.build(purpose: purpose, system: system, prompt: prompt, history: history, response_schema: response_schema,
                  **CallProfiles.fetch(purpose))
  end

  MAX_LADDER_GUIDANCE_CHARS = 54_000

  MAX_CONCEPT_GUIDE_LENGTH = 4_000

  RAW_SNIPPET_LIMIT = 500

  def initialize(api_key, provider_operation: nil)
    @api_key = api_key
    @provider_operation = provider_operation
    @conn = build_connection unless provider_operation
  end

  def self.for(user)
    ProviderRoute.build_service(user)
  end

  def inspect = "#<#{self.class.name}>"

  def bind_provider_route(route, operation)
    @provider_route, @provider_operation = route, operation
  end

  def self.quota_day_zone = "UTC"

  def self.quota_day(now)
    start = now.in_time_zone(quota_day_zone).beginning_of_day
    start...start.tomorrow.beginning_of_day
  end

  def self.available? = true
  def self.key_pattern = nil
  def self.provider_key = nil

  def self.judges_review_prose? = false
  def self.explicit_review_prose?(_route) = false
  def self.model_compatibility = nil

  Price = Data.define(:input, :output, :cache_write, :cache_read, :checked_on) do
    def initialize(checked_on:, **rates)
      super(checked_on:, **rates.to_h { |name, rate| [ name, Price.rate(name, rate) ] })
    end

    def self.rate(name, value)
      BigDecimal(value.to_s).tap { |rate| raise ArgumentError, "#{name} rate is negative" if rate.negative? }
    end
  end
  PRICE_PER_MILLION = {}.freeze

  def self.prices_usage? = false
  PRICED_TOKENS = { input: :input_tokens, output: :output_tokens,
                    cache_write: :cache_write_tokens, cache_read: :cache_read_tokens }.freeze

  def self.price_for(model) = self::PRICE_PER_MILLION[model]

  def self.cost_usd(result)
    return if !prices_usage? || result[:tokens_unknown]

    counts = PRICED_TOKENS.transform_values { |key| result[key].to_i }
    return BigDecimal(0) if counts.values.all?(&:zero?)

    price = price_for(result[:model]) or return
    counts.sum { |rate, count| count * price.public_send(rate) } / 1_000_000
  end

  KEY_CHECK_RESULTS = %i[accepted rejected refused unanswered].freeze

  def self.check_key(provider_key, api_key) = key_check_provider(provider_key).new(api_key).check_key

  def self.skip_key_check(provider_key)
    Rails.logger.info("#{key_check_tag(key_check_provider(provider_key))} result=skipped")
    :skipped
  end

  def self.key_check_provider(provider_key)
    provider = AiProvider.find(provider_key)
    raise SetupError, "No usable AI provider named #{provider_key.inspect} to check a key with" unless provider&.available?

    provider
  end

  def self.key_check_tag(provider) = "[key_check] provider=#{provider.provider_key}"

  def check_key
    response = Timeout.timeout(CallProfiles::KEY_CHECK_TOTAL_SECONDS) { key_check_connection.get(self.class::MODELS_URL) }
    key_check_result(response).tap { |result| log_key_check("result=#{result} status=#{response.status}") }
  rescue Faraday::Error, Timeout::Error => e
    key_check_unanswered(e, :info)
  rescue StandardError => e
    key_check_unanswered(e, :error)
  end

  JudgedSet = Data.define(:problem_set, :dropped_sections, :outcomes, :plan_notes, :solves, :schedule_context, :credential_identity,
                         :generation_credentials, :generation_targets, :finding_target, :plan, :reminders) do
    def initialize(solves: [], schedule_context: nil, credential_identity: nil, generation_credentials: [], generation_targets: nil, finding_target: nil,
                   plan: nil, reminders: nil, **) = super
  end

  def model_for(purpose) = explicit_routing? ? @provider_operation.model_for(purpose) : routed_model(purpose)

  def generate_judged_exercise(user, language: user.language_for_today, deadline: GenerationDeadline::NONE, schedule_context: nil, finding_source: nil, immediate: false)
    if immediate
      immediate_plan = ImmediateFindingPlan.for(user, finding_source, language: language)
    elsif finding_source
      finding = FindingJudgment.for(user, finding_source)
    end
    purposes = AiModelPreferences::GENERATION_PURPOSES
    @provider_operation.preflight!(*purposes) if explicit_routing?
    # archspec:disable-next-line methods.forbid -- AiService judges every draft it takes
    draft = ExerciseDraft.call(user, language: language, deadline: deadline, provider: exercise_draft_provider, schedule_context: schedule_context, finding: finding, immediate_plan: immediate_plan)
    draft = draft.with(draft_model: @last_model || model_for("generate_exercise"))
    finding = draft.finding
    JudgedGeneration.call(
      user: user, draft: draft, explicit_routes: explicit_routing?, finding: finding,
      providers: -> { fresh_service.judged_generation_provider(deadline, finding: finding) },
      finish: (->(set, **logs) { ExerciseDraft.finish(draft, set, provider: exercise_draft_provider, **logs) } unless immediate_plan)
    ).with(credential_identity: @provider_route&.credential_identity,
           generation_credentials: @provider_operation&.credentials_for(*purposes) || [],
           generation_targets: @provider_operation&.preferences&.generation_targets)
  end

  def review_sections(user, exercise, daily_response, sections:, finding_source: false, finding_target: nil)
    @provider_operation.preflight!("review_response") if explicit_routing?
    options = {}
    options[:finding_source] = true if finding_source
    options[:finding_target] = finding_target if finding_target
    ReviewGrading.call(
      user: user, exercise: exercise, response: daily_response, sections: sections,
      coach: LanguagePrompts.for(exercise.language)[:coach], providers: -> { fresh_service.review_grading_provider(**options) }
    )
  end

  def grade_immediate_finding(user, attempt, claim:)
    grade = ImmediateFindingGrade.for(user, attempt, claim: claim)
    raise ProviderError::InvalidResponseError, "The submitted practice no longer matches its reviewed source." unless grade

    request = AiService.request_for("review_response", **FindingTargetPrompt.immediate(grade))
    call_and_read(user, SensitiveRequest.new(**request.to_h), deadline: GenerationDeadline.new(attempt.claim_expires_at)) do |reply|
      raw = parse_json_object(reply[:text], reply: reply, subject: "immediate finding grade", log_raw: false)
      grade.result(raw) || invalid_reply!("The practice assessment did not cite the submitted evidence.", subject: "immediate finding grade", reply: reply, hide_cause: true)
    end
  end

  def review_grading_provider(**options)
    ReviewGrading::Provider.new(
      grade: ->(*args) { grade_review(*args, **options) }, judge_prose: method(:judge_review_prose), assess_difficulty: method(:assess_difficulty),
      translate: method(:translate_pseudocode), day_context: method(:build_review_day_context),
      provider_key: provider_for("review_response").provider_key, judges_prose: judges_review_prose?
    )
  end

  def generate_concept_reference(user, concept, language)
    config = LanguagePrompts.for(language)

    call_and_read(user, AiService.request_for("generate_concept_reference",
      **ConceptReferencePrompt.generate(concept: concept, language: language, coach: config[:coach], label: config[:label]))) do |result|
      reference = parse_json_object(result[:text], reply: result, subject: "concept reference")

      missing = ConceptReference::REFERENCE_FIELDS.reject { |field| reference[field].is_a?(String) && reference[field].strip.present? }
      invalid_reply!("Concept reference missing required field(s): #{missing.join(', ')}", subject: "concept reference", reply: result) if missing.any?

      normalize_optional_reference_fields!(reference)

      reference
    end
  end

  def generate_concept_ladder(user, reference)
    call_and_read(user, AiService.request_for("generate_concept_ladder",
      **ConceptReferencePrompt.ladder(concept: reference.concept, coach: LanguagePrompts.for(reference.language)[:coach],
                                      tagline: reference.tagline, explanation: reference.explanation))) do |result|
      reply = parse_json_object(result[:text], reply: result, subject: "concept ladder")
      ladder = ConceptReference::LADDER_FIELDS.index_with { |field| usable_optional_text(reply[field], ConceptReference::MAX_LADDER_RUNG_LENGTH) }

      missing = ladder.select { |_field, rung| rung.nil? }.keys
      invalid_reply!("Concept ladder missing usable rung(s): #{missing.join(', ')}", subject: "concept ladder", reply: result) if missing.any?

      ladder
    end
  end

  def generate_recognition_guide(user, group_key)
    call_and_read(user, AiService.request_for("generate_recognition_guide",
      **RecognitionGuidePrompt.generate(group_key: group_key, subject: recognition_subject(group_key)))) do |result|
      guide = parse_json_object(result[:text], reply: result, subject: "recognition guide")
      RecognitionGuide::FIELDS.each { |field| guide[field] = usable_optional_text(guide[field], MAX_CONCEPT_GUIDE_LENGTH) }

      missing = RecognitionGuide::FIELDS.select { |field| guide[field].nil? }
      invalid_reply!("Recognition guide missing usable field(s): #{missing.join(', ')}", subject: "recognition guide", reply: result) if missing.any?

      guide.slice(*RecognitionGuide::FIELDS)
    end
  end

  def explain_concept_differently(user, reference, prior_alternates: [])
    already_read = ConceptReference::REFERENCE_FIELDS.index_with { |field| reference.public_send(field) }

    call_and_read(user, AiService.request_for("explain_concept_differently",
      **ConceptReferencePrompt.reframe(concept: reference.concept, coach: LanguagePrompts.for(reference.language)[:coach],
                                       already_read: already_read, prior_alternates: prior_alternates))) do |result|
      text_or_raise(result, subject: "alternate concept explanation")
    end
  end

  def explain_differently(user, exercise, daily_response, section:, prior_alternates: [])
    review = daily_response.ai_review&.dig(section) || {}

    call_and_read(user, AiService.request_for("explain_differently",
      **ExplainDifferentlyPrompt.generate(
        coach: LanguagePrompts.for(exercise.language)[:coach], question: exercise.problem_set.dig(section, "question"),
        answer: daily_response.answer_in_words(section), missed: DailyResponse.review_points(review["missed"]),
        prior_alternates: prior_alternates, qualitative_feedback: qualitative_feedback_lines(daily_response, section, review)
      ))) do |result|
      text_or_raise(result, subject: "alternate explanation")
    end
  end

  def answer_follow_up(user, exercise, daily_response, section:, question:, thread: [])
    review = daily_response.ai_review&.dig(section) || {}

    call_and_read(user, AiService.request_for("review_follow_up",
      **FollowUpPrompt.generate(
        coach: LanguagePrompts.for(exercise.language)[:coach], exercise_question: exercise.problem_set.dig(section, "question"),
        review: review, answer: daily_response.answer_in_words(section), question: question, thread: thread,
        qualitative_feedback: qualitative_feedback_lines(daily_response, section, review)
      ))) do |result|
      text_or_raise(result, subject: "follow-up answer")
    end
  end

  def duck_response(user, exercise, section:, message:, thread: [], concept_examples: false)
    duck_call(user, exercise, section, message: message, thread: thread, concept_examples: concept_examples) do |result|
      text = text_or_raise(result, subject: "duck response")
      result[:truncated] ? "#{text}…" : text
    end
  end

  def labelled_duck_response(user, exercise, section:, message:, thread:, narrow:, concept_examples: false)
    duck_call(user, exercise, section, message: message, thread: thread,
      labelled: true, narrow: narrow, concept_examples: concept_examples) do |result|
      text = text_or_raise(result, subject: "duck response")
      read_model_reply(result, subject: "duck response") { DuckReply.read(text, truncated: result[:truncated]) }
    end
  end

  def critique_pseudocode(user, exercise, section:, pseudocode:)
    prompt = PseudocodePrompt.critique(problem_statement: problem_statement(exercise, section), pseudocode: pseudocode)
    call_and_read(user, AiService.request_for("pseudocode_critique", **prompt)) do |result|
      parsed     = parse_json_object(result[:text], reply: result, subject: "pseudocode critique", log_raw: false)
      gaps_found = parsed["gaps_found"]
      unless [ true, false ].include?(gaps_found)
        invalid_reply!("Pseudocode critique returned no usable \"gaps_found\" flag", subject: "pseudocode critique", reply: result)
      end

      gaps = ExerciseSection::PseudocodeToCode.normalize_critique(parsed["gaps"])
      invalid_reply!("Pseudocode critique claimed gaps but returned none usable", subject: "pseudocode critique", reply: result) if gaps_found && gaps.empty?

      log_pseudocode_critique(user, gaps_found, gaps)
      { gaps_found: gaps_found, gaps: gaps_found ? gaps : [] }
    end
  end

  def translate_pseudocode(user, exercise, section:, pseudocode:)
    prompt = PseudocodePrompt.translate(problem_statement: problem_statement(exercise, section), pseudocode: pseudocode,
                                        language_label: LanguagePrompts.for(exercise.language)[:label])
    call_and_read(user, AiService.request_for("pseudocode_translate", **prompt)) do |result|
      code = UserText.normalize(text_or_raise(result, subject: "pseudocode translation"))
      if code.length > MAX_GENERATED_CODE_LENGTH
        invalid_reply!("Pseudocode translation came back too long to be usable (#{code.length} characters)", subject: "pseudocode translation", reply: result)
      end

      code
    end
  end

  def judge_section(user, kind, section, rung:, locked:, deadline: GenerationDeadline::NONE, prior_finding_artifact: nil, immediate: false, assess_demand: false, demand_mode: nil)
    prompt = if prior_finding_artifact
      SectionJudgePrompt.for_finding(kind, section, rung: rung, locked: locked, prior_artifact: prior_finding_artifact, immediate: immediate)
    else
      SectionJudgePrompt.generate(kind: kind, section: section, rung: rung, locked: locked, assess_demand: assess_demand, demand_mode: demand_mode)
    end
    request = AiService.request_for("judge_section", **prompt)
    request = SensitiveRequest.new(**request.to_h) if prior_finding_artifact
    call_and_read(user, request, deadline: deadline) do |result|
      log_raw = !prior_finding_artifact && kind.judge_solve_options.nil? && kind.judge_variant(section).nil?
      raw = parse_json_object(result[:text], reply: result, subject: "#{kind.key} verdict", log_raw: log_raw)
      prior_finding_artifact ? FindingJudgment.parse(raw, section) : JudgeVerdict.parse(raw, kind: kind, section: section, rung: rung, assess_demand: assess_demand && prior_finding_artifact.nil?, demand_mode: demand_mode)
    end
  end

  def check_reference(user, kind, section, deadline: GenerationDeadline::NONE)
    request = AiService.request_for("judge_section", **ReferenceCheckPrompt.generate(kind: kind, section: section))
    sensitive = SensitiveRequest.new(**request.to_h, **CallProfiles::REFERENCE_CHECK)
    call_and_read(user, sensitive, deadline: deadline) { |result| reference_verdict(result) }
  end

  def judge_review_prose(user, kind, review, coach:)
    projection = ReviewProseVerdict.project(review)
    call_and_read(user, AiService.request_for("judge_review",
      **ReviewProseJudgePrompt.generate(kind: kind, coach: coach, projection: projection))) do |result|
      raw = parse_json_object(result[:text], reply: result, subject: "review prose verdict", log_raw: false)
      ReviewProseVerdict.parse(raw, projection: projection)
    end
  end

  def extract_learner_items(user, buckets:, day:, sections:, note:, explanation:, open_items:, earlier_items:)
    concepts = buckets.index_with { |bucket| ConceptBucket.vocabulary_for(bucket) }
    call_and_read(user, AiService.request_for("extract_learner_items",
      **LearnerItemsPrompt.generate(concepts: concepts, sections: sections, note: note, explanation: explanation,
                                    open_items: open_items, earlier_items: earlier_items))) do |result|
      raw = parse_json_object(result[:text], reply: result, subject: "learner items", log_raw: false)
      read_model_reply(result, subject: "learner items") { LearnerItemsReply.parse(raw, day: day, buckets: buckets) }
    end
  end

  def explanation_reply(user, concept:, phrasing:, explanation:)
    call_and_read(user, AiService.request_for("explanation_reply",
      **ExplanationReplyPrompt.generate(concept: concept, phrasing: phrasing, explanation: explanation))) do |result|
      raw = parse_json_object(result[:text], reply: result, subject: "explanation reply", log_raw: false)
      read_model_reply(result, subject: "explanation reply") { ExplanationReply.parse(raw) }
    end
  end

  def generate_recall_question(user, objective:, sections:, question_id:)
    criterion = FindingCriterion.find(objective.criterion, version: objective.criterion_version)&.description
    call_and_read(user, AiService.request_for("generate_recall_question",
      **RecallQuestionPrompt.generate(concept: objective.concept, purpose: objective.purpose, criterion: criterion,
                                      coach: LanguagePrompts.for(objective.bucket)[:coach], sections: sections))) do |result|
      reply = parse_json_object(result[:text], reply: result, subject: "recall question", log_raw: false)
      RecallQuestionIngest.call(reply, objective: objective, question_id: question_id) ||
        invalid_reply!("Recall question failed its boundary checks", subject: "recall question", reply: result)
    end
  end

  def judge_recall_question(user, stem:, choices:, sections:)
    call_and_read(user, AiService.request_for("judge_recall_question",
      **RecallJudgePrompt.generate(stem: stem, choices: choices, sections: sections))) do |result|
      RecallJudgment.parse(parse_json_object(result[:text], reply: result, subject: "recall verdict", log_raw: false)) ||
        invalid_reply!("Recall verdict did not match its schema", subject: "recall verdict", reply: result)
    end
  end

  def recall_question_provider
    DailyRecallPreparation::Provider.new(generate: method(:generate_recall_question), judge: method(:judge_recall_question))
  end

  def self.error_code_for(error) = error.is_a?(ProviderError) ? error.class.error_code : ProviderError.error_code

  def self.failure_code_for(error) = error.is_a?(ProviderError) ? error.class.failure_code : ProviderError.failure_code

  def self.judge_fallback_reason(error)
    case error
    when JudgeVerdict::Invalid, ReviewProseVerdict::Invalid then "invalid_output"
    when Timeout::Error                                     then ProviderError::TimeoutError.judge_fallback_reason
    when ProviderError then error.class.judge_fallback_reason || http_status_code_for(error) || error_code_for(error)
    else                                                         error_code_for(error)
    end
  end

  def self.http_status_code_for(error)
    "http_#{error.http_status}" if error.instance_of?(ProviderError) && error.http_status
  end

  def exercise_draft_provider
    ExerciseDraft::Provider.new(
      prompt: ->(*args, **options) { generation_prompt(*args, **options) },
      generate: ->(*args, **options, &reader) { generate_problem_set(*args, **options, &reader) },
      record_suggestion: ->(suggestion) { record_suggested_concept(suggestion) }
    )
  end

  protected

  attr_reader :last_model

  def execute_bound_request(user, request, deadline:)
    @provider_route&.check_owner!(user)
    @last_model = nil
    deadline.ensure_fits!(request)
    request = SensitiveRequest.new(**request.to_h) if explicit_routing? && !request.sensitive?
    result = tracked_call(user, request)
    raise_for_reply!(result, request.allow_truncated)
    result.merge(provider: self.class.provider_key, requested_model: routed_model(request.purpose))
  end

  def judged_generation_provider(deadline = GenerationDeadline::NONE, finding: nil)
    JudgedGeneration::Provider.new(
      judge_section: ->(*args, **options) { judge_section(*args, **options, deadline: deadline) },
      check_reference: ->(user, kind, section) { check_reference(user, kind, section, deadline: deadline) },
      retry_section: ->(draft, kind, concept, cause) { retry_with_model(draft, kind, concept, cause, deadline: deadline, finding: finding) },
      judge_identity: -> { { judge_provider: provider_for("judge_section").provider_key, judge_model: @last_model || model_for("judge_section") } }
    )
  end

  private

  def reference_verdict(result)
    raw = parse_json_object(result[:text], reply: result, subject: "reference verdict", log_raw: false)
    raise JudgeVerdict::Invalid unless raw.keys == [ "status" ] && ReferenceCheckPrompt::STATUSES.include?(raw["status"])

    raw["status"] == "keep"
  rescue ProviderError::InvalidResponseError
    raise JudgeVerdict::Invalid, cause: nil
  end

  def retry_with_model(draft, kind, concept, cause, deadline:, finding: nil)
    section = retry_section(draft, kind, concept, cause, deadline: deadline, finding: finding)
    JudgedGeneration::Retry.new(section: section, draft_model: @last_model || model_for("retry_section")) if section
  end

  def retry_section(draft, kind, concept, cause = nil, deadline: GenerationDeadline::NONE, finding: nil)
    ExerciseDraft.retry_section(draft, kind, concept, cause: cause, deadline: deadline, provider: exercise_draft_provider, finding: finding)
  end

  def record_suggested_concept(suggestion) = SuggestedConcept.record!(language: suggestion.bucket, name: suggestion.name)

  def generate_problem_set(user, purpose, language, prompt, subject:, deadline: GenerationDeadline::NONE)
    request = AiService.request_for(purpose, system: build_system_prompt(language), prompt: prompt)
    call_and_read(user, request, deadline: deadline) do |result|
      parsed = parse_json_object(result[:text], reply: result, subject: subject, log_raw: false)
      block_given? ? read_model_reply(result, subject: subject) { yield parsed } : parsed
    end
  end

  def generation_prompt(user, language, plan:, history:, delivered_history:, difficulty:, ladders:,
                        kind_rungs: nil, skill_level: user.skill_level, adjustments: nil, focus_areas: user.focus_areas, reminders: nil)
    GenerationPrompt.new(user, language, plan: plan, history: history, delivered_history: delivered_history, difficulty: difficulty, ladders: ladders,
                         retention_annotation: method(:annotate_retention_concept), kind_rungs: kind_rungs, skill_level: skill_level,
                         adjustments: adjustments, focus_areas: focus_areas, reminders: reminders)
  end

  def normalize_optional_reference_fields!(reference)
    ConceptReference::GUIDE_FIELDS.each { |field| reference[field] = usable_optional_text(reference[field], MAX_CONCEPT_GUIDE_LENGTH) }
    ConceptReference::LADDER_FIELDS.each { |field| reference[field] = usable_optional_text(reference[field], ConceptReference::MAX_LADDER_RUNG_LENGTH) }
    reference["lesson"] = ConceptLesson.from_provider(reference["lesson"])
  end

  def usable_optional_text(value, max_length)
    text = value.is_a?(String) ? value.strip : nil

    text.blank? || text.length > max_length ? nil : text
  end

  def flatten_history(history, prompt)
    return prompt if history.empty?

    "Conversation so far:\n#{render_thread(history)}\n\n#{prompt}"
  end

  def render_thread(thread)
    thread.map { |turn| "#{turn[:role] == "assistant" ? "You" : "Them"}: #{turn[:content]}" }.join("\n")
  end

  def problem_statement(exercise, section) = exercise.problem_set.dig(section.to_s, "problem_statement")

  def duck_call(user, exercise, section, **turn, &read)
    request = AiService.request_for("duck_thread", **DuckPrompt.generate(section_data: exercise.visible_section(section), **turn))
    call_and_read(user, request, &read)
  end

  def log_pseudocode_critique(user, gaps_found, gaps)
    Rails.logger.info(
      "[pseudocode] user=#{user.id} date=#{Date.current} phase=critique " \
      "gaps_found=#{gaps_found} gaps=#{gaps.size}"
    )
  end

  def text_or_raise(result, subject:)
    text = result[:text].to_s.strip
    invalid_reply!("Provider returned an empty #{subject}", subject: subject, reply: result) if text.blank?
    text
  end

  def annotate_retention_concept(cm, kinds, language, code_review_mode, rungs, gotcha: nil)
    day_hosts = DayHosts.new(language, mode: code_review_mode, gotcha: gotcha, rungs: rungs)
    hosts = day_hosts.hosts(kinds, cm.concept, cm.language).map(&:key)
    return nil if hosts.empty?

    "#{cm.concept} (#{hosts.to_sentence(two_words_connector: ' or ', last_word_connector: ', or ')})"
  end

  def call(request)
    resp = post(request_body(request), request)
    raise_for_status(resp, sensitive: request.sensitive?) unless resp.success?
    parsed = parse_provider_envelope(resp.body, provider: provider_name, sensitive: request.sensitive?)
    result = read_result(parsed, request)
    model = ProviderRoute.reported_model(parsed["model"], key: @api_key)
    result[:reported_model] = model if model
    result[:refusal] = "unspecified" if request.sensitive? && result[:refusal]
    result.merge(http_status: resp.status)
  rescue Faraday::Error => e
    detail = ": #{e.message}" unless request.sensitive?
    error = e.is_a?(Faraday::TimeoutError) ? ProviderError::TimeoutError : ProviderError::NetworkError
    raise error, "Network error calling #{provider_name}#{detail}", cause: (e unless request.sensitive?)
  end

  def post(body, request)
    @conn.post(self.class::API_URL, body.to_json) do |req|
      req.options.timeout = request.read_timeout
      req.options.context = (req.options.context || {}).merge(long_running: long_running?(request), single_attempt: request.single_attempt)
      if @provider_route
        req.options.context[:verify_provider_attempt] = ->(previous_attempt) { @provider_route.check_attempt!(key: @api_key, previous_attempt:) }
      end
    end
  end

  def long_running?(request) = request.read_timeout > CallProfiles::READ_TIMEOUT

  # Subclasses supply API_URL, MODELS_URL and the hooks below; build_connection returns a Faraday::Connection, read_result text, token and cache counts, model, truncated and refusal.
  def request_body(_request)
    raise NotImplementedError, "#{self.class} must implement #request_body"
  end

  def read_result(_parsed, _request)
    raise NotImplementedError, "#{self.class} must implement #read_result"
  end

  def provider_name
    raise NotImplementedError, "#{self.class} must implement #provider_name"
  end

  def raise_for_status(_resp, sensitive: false)
    raise NotImplementedError, "#{self.class} must implement #raise_for_status"
  end

  def build_connection
    raise NotImplementedError, "#{self.class} must implement #build_connection"
  end

  def auth_headers
    raise NotImplementedError, "#{self.class} must implement #auth_headers"
  end

  def key_check_connection
    Faraday.new do |f|
      f.options.open_timeout = CallProfiles::KEY_CHECK_OPEN_TIMEOUT
      f.options.timeout      = CallProfiles::KEY_CHECK_READ_TIMEOUT
      auth_headers.each { |name, value| f.headers[name] = value }
      f.adapter :net_http
    end
  end

  def key_check_result(response)
    return :accepted if response.success?
    return :rejected if key_rejected?(response)

    response.status == 403 ? :refused : :unanswered
  end

  def key_rejected?(response) = response.status == 401

  def key_check_unanswered(error, level)
    log_key_check("result=unanswered error=#{error.class}", level)
    :unanswered
  end

  def log_key_check(outcome, level = :info)
    Rails.logger.public_send(level, "#{AiService.key_check_tag(self.class)} #{outcome}")
  end

  def provider_connection(retry_options, headers)
    Faraday.new do |f|
      f.options.open_timeout = CallProfiles::OPEN_TIMEOUT
      f.options.timeout      = CallProfiles::READ_TIMEOUT
      headers.each { |name, value| f.headers[name] = value }
      f.headers["content-type"] = "application/json"
      f.request :retry, retry_options
      f.use ProviderRoute::Attempt
      f.adapter :net_http
    end
  end

  def build_system_prompt(language = "ruby_rails") = GenerationPrompt.system_prompt(**LanguagePrompts.for(language).slice(:coach, :focus))

  def build_review_day_context(coach, exercise, daily_response)
    ratings  = daily_response.section_ratings
    sections = exercise.active_section_keys.map do |key|
      { key: key, section: (daily_response.section_with_stages(key, exercise.problem_set[key]) || {}).merge("rounds" => daily_response.pseudocode_round(key)),
        answer: daily_response.answer_for(key), rating: ratings[key] }
    end

    ReviewPrompt.day_system(coach: coach, sections: sections)
  end

  def qualitative_feedback_lines(response, section, review)
    variant = ExerciseSection.find(section)&.grading_variant(response.section_data(section))
    variant&.public_feedback(review, locale: :en)&.map { |label, text| "#{label}: #{text}" }
  end

  def build_review_section_prompt(exercise, daily_response, section)
    ReviewPrompt.for_section(key: section, section: daily_response.section_with_stages(section, exercise.problem_set[section]) || {},
                             answer: daily_response.answer_for(section),
                             answered: daily_response.answered?(section), rung: review_rung(exercise, daily_response, section),
                             why: ReviewMissReason.enabled?)
  end

  def review_rung(exercise, daily_response, section)
    stamped = exercise.problem_set.dig(section, "pitched_at")
    KindDifficulty::LEVELS.include?(stamped) ? stamped : current_rung(daily_response.user, section)
  end

  def current_rung(user, section)
    difficulty = user ? KindDifficulty.for(user) : KindDifficulty.none
    difficulty.rung_for(ExerciseSection.for(section), skill_level: user&.skill_level)
  end

  INFRASTRUCTURE_ERRORS = [
    ActiveRecord::ConnectionNotEstablished,
    Timeout::Error,
    IOError
  ].freeze

  def grade_review(user, exercise, daily_response, section, context, finding_source: false, finding_target: nil)
    data = exercise.problem_set[section]
    variant = ExerciseSection.for(section).grading_variant(data)
    return grade_variant(variant, user, exercise, daily_response, section, context) if variant

    source = finding_source == true && exercise.user_id == user.id && daily_response.daily_exercise_id == exercise.id &&
      FindingSource.eligible_section?(daily_response, section)
    target = FindingTargetGrade.for(user: user, exercise: exercise, response: daily_response, section: section, target: finding_target) if finding_target
    prompt = build_review_section_prompt(exercise, daily_response, section)
    prompt += "\n#{FindingSourcePrompt.render(section, data)}" if source
    prompt += "\n#{FindingTargetPrompt.render(target)}" if target
    request = AiService.request_for("review_response", system: context, prompt: prompt)
    request = SensitiveRequest.new(**request.to_h) if source || target
    call_and_read(user, request) do |result|
      raw = parse_json_object(result[:text], reply: result, subject: "#{section} review", log_raw: false)
      review = raw.except(ReviewProseVerdict::ORIGINAL_KEY, "rubric").merge("rubric" => ReviewedSectionResults::RUBRIC_VERSION)
      grounded = FindingSource.review_with_citation(review, key: section, data: data, answer: daily_response.answer_for(section), requested: source)
      FindingTargetGrade.apply(grounded, target)
    end
  end

  def grade_variant(variant, user, exercise, response, section, context)
    unless authorized_variant_grade?(user, exercise, response, section)
      raise ProviderError::InvalidResponseError, "PR Review grading requires a current submitted review claim"
    end

    data = exercise.problem_set.fetch(section)
    return variant.unavailable unless variant.gradable?(data, language: exercise.language)
    return variant.skipped unless response.answered?(section)

    request = AiService.request_for("review_response", system: context,
      prompt: ReviewPrompt.for_variant(variant, key: section, section: data))
    call_and_read(user, SensitiveRequest.new(**request.to_h)) do |result|
      variant.parse(parse_json_object(result[:text], reply: result, subject: "#{section} review", log_raw: false), section: data)
      rescue ExerciseSection::InvalidGrade => error
        invalid_reply!(error.message, subject: "#{section} review", reply: result)
    end
  end

  def authorized_variant_grade?(user, exercise, response, section)
    exercise.user_id == user.id && response.user_id == user.id && response.daily_exercise_id == exercise.id &&
      response.submitted? && response.reviewing? && !response.section_reviewed?(section) && exercise.active_section_keys.include?(section) &&
      DailyResponse.submitted.exists?(id: response.id, user_id: user.id, daily_exercise_id: exercise.id, reviewing_since: response.reviewing_since)
  end

  def assess_difficulty(user, exercise, sections:)
    call_and_read(user, AiService.request_for("assess_difficulty",
      **DifficultyPrompt.generate(coach: LanguagePrompts.for(exercise.language)[:coach],
                                  sections: sections.to_h { |section| [ section, exercise.problem_set[section.to_s] ] }))) do |result|
      assessed = parse_json_object(result[:text], reply: result, subject: "difficulty assessment")
      sections.to_h { |section| [ section, DailyResponse.usable_difficulty(assessed[section]) ] }.compact
    end
  end

  def recognition_subject(group_key)
    RecognitionGuide::NAMED_GROUP_SUBJECTS.fetch(group_key) { LanguagePrompts::ALL.fetch(group_key).fetch(:focus) }
  end

  # A non-Hash must fail here: an array saved to ai_review is truthy, flips #reviewed? and strands an empty review.
  def parse_json_object(text, subject:, log_raw: true, reply: {})
    parsed = parse_json_response(text, subject: subject, log_raw: log_raw, reply: reply)
    return parsed if parsed.is_a?(Hash)

    invalid_reply!("Provider returned #{parsed.class} instead of a JSON object for the #{subject}", subject: subject, reply: reply)
  end

  def parse_json_response(text, subject: "response", log_raw: true, reply: {})
    log_raw = false if explicit_routing?
    clean = text.to_s.gsub(/\A```(?:json)?\n?/, "").gsub(/\n?```\z/, "").strip
    JSON.parse(clean)
  rescue JSON::ParserError => e
    invalid_reply!("Provider returned invalid JSON for the #{subject}", subject: subject, reply: reply, hide_cause: true) unless log_raw

    log_raw_snippet("Invalid JSON from provider", text)
    invalid_reply!("Provider returned invalid JSON: #{e.message}", subject: subject, reply: reply)
  end

  def read_model_reply(reply, subject:)
    yield
  rescue ProviderError::InvalidResponseError
    log_invalid_reply(reply, subject: subject)
    raise
  end

  def log_invalid_reply(reply, subject:)
    write_failure_line("subject=#{subject.inspect}", ProviderError::InvalidResponseError.failure_code,
                       model: reply[:requested_model] || reply[:model], http_status: reply[:http_status],
                       provider: reply[:provider] || self.class.provider_key)
  end

  def invalid_reply!(message, subject:, reply: {}, hide_cause: false)
    log_invalid_reply(reply, subject: subject)
    raise ProviderError::InvalidResponseError, message, cause: nil if hide_cause

    raise ProviderError::InvalidResponseError, message
  end

  def parse_provider_envelope(body, provider:, sensitive: false)
    parsed = JSON.parse(body.to_s)
    return parsed if parsed.is_a?(Hash)

    unreadable_envelope!(body, provider, sensitive: sensitive)
  rescue JSON::ParserError
    unreadable_envelope!(body, provider, sensitive: sensitive)
  end

  def unreadable_envelope!(body, provider, sensitive: false)
    text = body.to_s
    if sensitive || text.lstrip.start_with?("{", "[", '"')
      Rails.logger.error("Unreadable #{provider} response body: #{text.bytesize} bytes of cut-off JSON, withheld")
    else
      log_raw_snippet("Unreadable #{provider} response body", text)
    end
    raise ProviderError::InvalidResponseError, "#{provider} returned an unreadable response", cause: ($! unless sensitive)
  end

  def provider_http_error(response, error, sensitive:)
    fallback = "#{provider_name} API error #{response.status}"
    log_raw_snippet("#{fallback} body", response.body) unless sensitive
    message = sensitive ? fallback : extract_provider_message(error, fallback: fallback)
    ProviderError.new(message, http_status: response.status)
  end

  def safe_quota_id(quota_id, sensitive:)
    return quota_id unless sensitive

    "PerDay" if quota_id.to_s.match?(ProviderFailure::DAILY_QUOTA_PATTERN)
  end

  def extract_provider_message(error, fallback:)
    message = error["message"]
    message.is_a?(String) && message.present? ? message : fallback
  end

  def raise_if_key_rejected(company, status)
    return unless [ 401, 403 ].include?(status)

    Rails.logger.error("#{company} authentication failed (HTTP #{status})")
    raise ProviderError::AuthenticationError.new("#{company} rejected your API key or its permissions. Check it in Settings.",
                                                 http_status: status)
  end

  def log_raw_snippet(label, content)
    text = content.to_s
    snippet = text.byteslice(0, RAW_SNIPPET_LIMIT).scrub
    snippet += "... (truncated, #{text.bytesize} bytes total)" if text.bytesize > RAW_SNIPPET_LIMIT
    Rails.logger.error("#{label}: #{snippet}")
  end

  def fresh_service
    return AiService.new(nil, provider_operation: @provider_operation) if explicit_routing? && !@provider_route

    self.class.new(@api_key).tap do |service|
      service.bind_provider_route(@provider_route, @provider_operation) if @provider_route
    end
  end

  def log_usage(user, result, purpose:)
    log_failure(result, purpose)
    ApiUsage.create!(
      user:       user,
      tokens_in:  result[:input_tokens].to_i,
      tokens_out: result[:output_tokens].to_i,
      model:      result[:model],
      requested_model: result[:requested_model],
      provider:   self.class.provider_key,
      cache_read_tokens:  result[:cache_read_tokens],
      cache_write_tokens: result[:cache_write_tokens],
      http_status: result[:http_status],
      failure:     result[:failure],
      quota_id:    result[:quota_id],
      cost_usd:    usage_cost(result),
      purpose:    purpose,
      date:       Date.current
    )
  rescue ActiveRecord::ActiveRecordError, ActiveModel::RangeError => e
    Rails.logger.warn(
      "[usage] ApiUsage log failed for purpose=#{purpose} user_id=#{user&.id} " \
      "tokens_in=#{result[:input_tokens].to_i} tokens_out=#{result[:output_tokens].to_i}: " \
      "#{e.class}"
    )
  end

  def log_failure(result, purpose)
    return unless result[:failure]

    write_failure_line("purpose=#{purpose}", result[:failure], model: result[:requested_model], http_status: result[:http_status])
  end

  def write_failure_line(source, failure, model:, http_status:, provider: self.class.provider_key)
    model = "[FILTERED]" if explicit_routing? && model
    Rails.logger.warn(
      "[provider_failure] #{source} provider=#{provider} model=#{model.inspect} " \
      "http_status=#{http_status.inspect} failure=#{failure}"
    )
  end

  def usage_cost(result)
    cost = self.class.cost_usd(result)
    log_missing_price(result) if cost.nil? && self.class.prices_usage? && !result[:tokens_unknown]
    cost
  end

  def log_missing_price(result)
    model = explicit_routing? || result[:reported_model] ? "the model used" : "model=#{result[:model].inspect}"
    Rails.logger.warn("[usage] #{self.class} has no price for #{model}; cost_usd left null")
  end

  def call_and_read(user, request, deadline: GenerationDeadline::NONE)
    result = call_and_log(user, request, deadline: deadline)
    yield result
  rescue ProviderError => error
    attribute_call_error(error, request)
    raise
  end

  def call_and_log(user, request, deadline: GenerationDeadline::NONE)
    client = @provider_operation&.alternative_for(request.purpose, @provider_route) || self
    client.execute_bound_request(user, request, deadline: deadline)
  rescue ProviderError => error
    attribute_call_error(error, request)
    raise
  ensure
    @last_model = client&.last_model || client&.model_for(request.purpose)
  end

  def attribute_call_error(error, request)
    error.provider ||= provider_for(request.purpose)&.provider_key
    error.purpose ||= request.purpose
  end

  def provider_for(purpose) = @provider_operation&.provider_for(purpose) || self.class

  def judges_review_prose? = @provider_operation ? @provider_operation.judges_review_prose? : self.class.judges_review_prose?

  def explicit_routing? = @provider_operation&.explicit?

  def explicit_model_route = @provider_route&.model_route

  def tracked_call(user, request)
    begin
      result = call(request)
    rescue ProviderError => e
      e.provider ||= self.class.provider_key
      log_usage(user, failed_call_result(e, request.purpose), purpose: request.purpose) if e.record_usage?
      @provider_route.note_model_denial!(user) if e.is_a?(ProviderError::ModelUnavailableError)
      raise
    end
    @last_model = result[:reported_model] || result[:model] || routed_model(request.purpose)
    attributed = result.merge(model: @last_model, requested_model: routed_model(request.purpose),
                              failure: reply_failure_code(result, request.allow_truncated))
    log_usage(user, attributed, purpose: request.purpose)
    result
  end

  def raise_for_reply!(result, allow_truncated)
    raise tagged(ProviderError.new(result[:error])) if result[:error]
    raise tagged(ProviderError::RefusalError.new("The provider declined this request (#{result[:refusal]})")) if result[:refusal]
    return unless result[:truncated] && !allow_truncated

    raise tagged(ProviderError::TruncatedResponseError.new("Provider did not finish its reply (#{output_count_text(result)})"))
  end

  def output_count_text(result)
    return "output token count unknown" if result[:tokens_unknown]

    "#{result[:output_tokens].to_i} output tokens, thinking included"
  end

  def tagged(error) = error.tap { |e| e.provider = self.class.provider_key }

  def unfinished_reply(usage, status, sensitive: false)
    shown_status = sensitive ? "withheld" : status.inspect
    Rails.logger.warn("#{provider_name} reply did not finish (status=#{shown_status})")
    usage.merge(error: "#{provider_name} did not complete its response. Try again.")
  end

  def failed_call_result(error, purpose)
    model = routed_model(purpose)
    { input_tokens: 0, output_tokens: 0, model: model, requested_model: model,
      http_status: error.http_status, failure: self.class.failure_code_for(error), quota_id: error.quota_id,
      tokens_unknown: error.class.leaves_tokens_unknown? }
  end

  def reply_failure_code(result, allow_truncated)
    return "provider_error" if result[:error]
    return "refusal" if result[:refusal]
    return "truncated" if result[:truncated] && !allow_truncated

    nil
  end

  def routed_model(_purpose) = nil

  def parse_error_body(body)
    parsed = JSON.parse(body.to_s)
    parsed.is_a?(Hash) ? parsed : {}
  rescue JSON::ParserError
    {}
  end

  def error_envelope(body) = object_field(parse_error_body(body), "error")

  def object_field(parent, key)
    value = parent[key]
    value.is_a?(Hash) ? value : {}
  end

  def object_list(parent, key)
    value = parent[key]
    value.is_a?(Array) ? value.grep(Hash) : []
  end

  def string_field(parent, key)
    value = parent[key]
    value if value.is_a?(String)
  end

  def joined_text(parts)
    texts = parts.map { |part| string_field(part, "text") }
    texts.join if texts.all?
  end

  def self.daily_quota_reset_at(failed_at)
    failed_at + 1.day
  end

  def retry_after_seconds(resp)
    value = resp.headers["retry-after"].to_s
    value.match?(/\A\d+\z/) ? value.to_i : nil
  end
end
