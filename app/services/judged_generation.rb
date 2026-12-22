# Design notes: docs/code-notes/app/services/judged_generation.md
class JudgedGeneration
  include ReferenceChecks
  include ReminderClaims

  # judge_identity reads the identity of the last judge call from this worker.
  Provider = Data.define(:judge_section, :retry_section, :judge_identity, :check_reference) do
    def initialize(judge_identity:, check_reference: nil, **)
      identify = judge_identity.respond_to?(:call) ? judge_identity : -> { judge_identity }
      super(judge_identity: identify, check_reference: check_reference, **)
    end
  end

  REJECT_SOLVE_MISMATCH_BELOW_PRINCIPAL = false

  RETRY_FIELDS = %i[retry_principle retry_issues retry_evidence retry_reason].freeze

  REFUSAL_DETAIL_LIMIT = 300

  Retry = Data.define(:section, :draft_model)
  RefusedRetry = Data.define(:cause)

  def self.call(user:, draft:, providers:, finish:, explicit_routes: false, finding: nil)
    new(user, draft, providers, finish, explicit_routes: explicit_routes, finding: finding).call
  end

  def initialize(user, draft, providers, finish, explicit_routes:, finding:)
    @finding = finding
    @draft_retry_causes = {}
    @demand_judgments = {}
    @explicit_routes = explicit_routes
    @user      = user
    @draft     = draft
    @providers = providers
    @finish    = finish
    @edit_check_lock = Mutex.new if ExerciseSection.ingest_variant_kind(mode: draft.plan.code_review_mode)
    @chains    = draft.kinds.to_h do |kind|
      [ kind.key, SolveChain.new(kind, rung: rung_for(kind), locked: draft.difficulty.locked?(kind)) ]
    end
  end

  def call
    set = take_reminder_claims(ProblemSetIngest.prune_to_expected_keys(@draft.problem_set, expected_keys: @draft.kinds.map(&:key)))
    outcomes = judge_all(set).merge(unusable_outcomes)

    resolve_rejections(outcomes).each do |key, section, outcome|
      outcomes[key] = outcome
      section ? set[key] = section : set.delete(key)
    end

    check_references(set, outcomes) unless @draft.plan.is_a?(ImmediateFindingPlan)
    dropped = outcomes.select { |_, outcome| outcome[:dropped] }.keys
    reject_empty_day!(set, dropped)
    finish(set, dropped, outcomes) if @finish
    AiService::JudgedSet.new(problem_set: set, dropped_sections: dropped, outcomes: outcomes, plan_notes: demand_notes(set),
                             solves: @chains.flat_map { |key, chain| chain.solves(dropped: dropped.include?(key)) },
                             schedule_context: @draft.schedule_context, finding_target: @finding_target, plan: @draft.plan, reminders: reminders_used(set))
  end

  private

  def demand_notes(set)
    notes = @draft.plan.notes(kind_rungs: @draft.kind_rungs)
    evidence = set.filter_map do |key, section|
      kind = ExerciseSection.for(key)
      next unless demand_enabled?(kind, section)

      saved = DemandJudgment.verified(@demand_judgments[key], kind: kind, section: section, rung: rung_for(kind), notes: { DemandJudgment::MODES_FIELD => { key => kind.demand_mode(@draft.plan).to_s } })
      [ key, saved ] if saved
    end.to_h
    evidence.empty? ? notes : notes.merge(DemandJudgment::FIELD => evidence, DemandJudgment::MODES_FIELD => evidence.keys.index_with { |key| ExerciseSection.for(key).demand_mode(@draft.plan).to_s })
  end

  def unusable_outcomes
    planned = @draft.kinds.map(&:key)
    Array(@draft.unusable_sections).select { |section| planned.include?(section.key) }.to_h do |section|
      [ section.key, { status: :reject, issues: [], principle: nil, retries: 0, dropped: false, fallback: nil,
                       latency_ms: 0, unusable: true } ]
    end
  end

  def drafted_concept(key)
    @draft.problem_set.dig(key, "concept") ||
      Array(@draft.unusable_sections).find { |section| section.key == key }&.concept
  end

  def reject_empty_day!(set, dropped)
    return if ExerciseSection.resolved_keys(set, daily: @draft.plan.daily_kinds).any?

    Rails.logger.warn("[judge_all_rejected] user=#{@user.id} dropped=#{dropped.join(',')}")
    raise ProviderError::AllSectionsRejectedError
  end

  def finish(set, dropped, outcomes)
    dropped_concepts = dropped.to_h { |key| [ key, drafted_concept(key) ] }
    @finish.call(set, dropped_concepts: dropped_concepts, judge: outcomes, unhosted: UnhostedConcepts.for(@draft.plan, dropped_concepts))
  end

  def judge_all(set)
    threads = @draft.kinds.filter_map do |kind|
      section = set[kind.key]
      CallerZoneThread.start { judge_outcome(kind, section) } if section
    end

    threads.map(&:value).each_with_object({}) do |(key, outcome, section, retry_cause), outcomes|
      section ? set[key] = section : set.delete(key)
      outcomes[key] = outcome
      @draft_retry_causes[key] = retry_cause
    end
  end

  def resolve_rejections(outcomes)
    rejected_keys(outcomes).map { |key|
      kind = ExerciseSection.find(key)
      CallerZoneThread.start { [ key, *resolve_rejection(kind, drafted_concept(key), outcomes[key]) ] }
    }.map(&:value)
  end

  def judge_outcome(kind, section)
    verdict, latency, pass = judge_with_fallback(kind, section)
    verdict, extra_latency = admit_variant(kind, section, verdict)
    outcome = { status: :keep, issues: [], principle: nil, retries: 0,
                dropped: false, fallback: nil, latency_ms: latency + extra_latency }
    matched = record_pass(kind, section, verdict, pass, attempt: 0)
    return unjudged_draft(kind, section, outcome.merge(fallback: verdict)) if verdict.is_a?(String)

    verdict = settled(kind, verdict, matched)
    chain(kind).settle(0) unless verdict.reject?
    shipped, outcome = confirmed_edit(kind, section, verdict, with_solve(outcome, matched).merge(judgment(kind, section, verdict)))
    [ kind.key, outcome, shipped, verdict.retry_cause ]
  end

  def admit_variant(kind, section, verdict)
    variant = kind.judge_variant(section)
    return [ verdict, 0 ] if variant.nil? || verdict.is_a?(String) || verdict.reject?

    return [ variant_disagreement, 0 ] unless variant.matches_key?(section, verdict)
    return [ verdict, 0 ] unless verdict.edit?
    return [ variant_disagreement, 0 ] unless variant.valid_edit?(verdict.fields) && reserve_edit_check

    edited = apply_verdict(verdict, section)
    check, latency, = judge_with_fallback(kind, edited)
    accepted = !check.is_a?(String) && check.status == :keep && variant.matches_key?(edited, check)
    [ accepted ? verdict : variant_disagreement, latency ]
  end

  def variant_disagreement = JudgeVerdict.new(status: :reject, principle: "underdetermined")

  def reserve_edit_check
    return true unless @edit_check_lock

    @edit_check_lock.synchronize do
      return false if @edit_checked

      @edit_checked = true
    end
  end

  def unjudged_draft(kind, section, outcome)
    return [ kind.key, outcome.merge(dropped: true), nil ] if @finding || !kind.ships_unjudged?(section)

    chain(kind).settle(0)
    [ kind.key, outcome, section ]
  end

  def confirmed_edit(kind, section, verdict, outcome)
    edited = apply_verdict(verdict, section)
    return [ edited, outcome ] unless verdict.edit? && kind.rejudge_edits?
    return [ section, outcome.merge(edit_reverted: true) ] unless reserve_edit_check

    check, latency, pass = judge_with_fallback(kind, edited)
    matched = check.is_a?(String) ? nil : solve_matched(kind, edited, check)
    outcome = with_solve(outcome, matched).merge(latency_ms: outcome[:latency_ms] + latency)
    reason  = revert_reason(check, matched)
    chain(kind).record_edit_check(edited, check, matched, pass, revert_reason: reason)
    [ reason ? section : edited, outcome.merge(edit_reverted: !reason.nil?) ]
  end

  def revert_reason(check, matched)
    if check.is_a?(String) then "judge_failed"
    elsif check.reject?    then "judge_rejected"
    elsif matched == false then "solve_mismatch"
    end
  end

  # `source` marks a scenario ProblemSetIngest stamped from the real file, which the judge must not rewrite.
  def apply_verdict(verdict, section)
    edited = verdict.apply(section)
    return edited if section["source"].blank?

    edited.merge("scenario" => section["scenario"])
  end

  def judgment(kind, section, verdict)
    summary = { status: verdict.status, issues: issue_types(verdict), principle: verdict.principle }
    return summary if kind.judge_solve_options || kind.judge_variant(section)

    summary.merge(evidence: verdict.evidence, reason: verdict.reason)
  end

  def issue_types(verdict) = verdict.issues.map { |issue| issue[:type] }

  def rejected_keys(outcomes)
    outcomes.select { |_, outcome| outcome[:status] == :reject }.keys
  end

  def resolve_rejection(kind, concept, outcome)
    retry_fields = kind.judge_solve_options ? RETRY_FIELDS - %i[retry_evidence retry_reason] : RETRY_FIELDS
    outcome = outcome.merge(retries: 0, **retry_fields.index_with { [] })
    concept = @finding.criterion.concept if @finding
    return drop(outcome) if concept.nil? || concept == "other"

    cause = draft_cause(kind)
    @draft.plan.judge_retries(kind).times do
      retried = retry_section(kind, concept, cause)
      return drop(outcome) if retried.nil?

      if retried.is_a?(RefusedRetry)
        outcome, cause = spent_on_unusable(outcome), retried.cause
      else
        section, outcome, settled, cause = rejudge(kind, retried, outcome)
        return [ section, outcome ] if settled
      end
    end
    drop(outcome)
  end

  def draft_cause(kind)
    refused = Array(@draft.unusable_sections).find { |section| section.key == kind.key }
    @draft_retry_causes[kind.key] || ProviderError::UnusableSectionError.retry_cause(refused&.code, refused&.failure)
  end

  def spent_on_unusable(outcome)
    outcome.merge(unusable_retries: outcome.fetch(:unusable_retries, 0) + 1)
  end

  def rejudge(kind, retry_result, outcome)
    retried = take_reminder_claim(kind.key, retry_result.section)
    verdict, latency, pass = judge_with_fallback(kind, retried)
    verdict, extra_latency = admit_variant(kind, retried, verdict)
    outcome = outcome.merge(retries: outcome[:retries] + 1, latency_ms: outcome[:latency_ms] + latency + extra_latency)
    matched = record_pass(kind, retried, verdict, pass, attempt: outcome[:retries], draft_model: retry_result.draft_model)
    return unjudged_retry(kind, retried, record_attempt(outcome).merge(fallback: verdict)) if verdict.is_a?(String)

    verdict = settled(kind, verdict, matched)
    outcome = record_attempt(with_solve(outcome, matched), verdict, private_judgment: kind.judge_variant(retried).present?)
    return [ retried, outcome, false, verdict.retry_cause ] if verdict.reject?

    chain(kind).settle(outcome[:retries])

    # Keep the draft's principle and issues: they are the only record that this section was ever rejected.
    shipped, outcome = confirmed_edit(kind, retried, verdict, outcome.merge(status: verdict.status))
    [ shipped, outcome, true ]
  end

  def unjudged_retry(kind, retried, outcome)
    return [ *drop(outcome), true ] unless ships_retry_unjudged?(kind, retried, outcome)

    chain(kind).settle(outcome[:retries])
    [ retried, outcome.merge(status: :keep), true ]
  end

  def ships_retry_unjudged?(kind, retried, outcome)
    !@finding && outcome[:fallback] != ProviderError::DeadlineError.judge_fallback_reason && kind.ships_unjudged?(retried)
  end

  def record_attempt(outcome, verdict = nil, private_judgment: false)
    attempt = { retry_principle: verdict&.principle, retry_issues: verdict ? issue_types(verdict) : [],
                retry_evidence: (verdict&.evidence unless private_judgment), retry_reason: (verdict&.reason unless private_judgment) }
    outcome.merge(attempt.slice(*outcome.keys).to_h { |field, value| [ field, outcome[field] + [ value ] ] })
  end

  def drop(outcome)
    [ nil, outcome.merge(dropped: true) ]
  end

  def solve_matched(kind, section, verdict)
    return if verdict.solve.nil?

    kind.solve_matches_key?(section, verdict.solve).tap do |matched|
      Rails.logger.warn("[judge_solve_mismatch] user=#{@user.id} section=#{kind.key} rung=#{rung_for(kind)}") unless matched
    end
  end

  def record_pass(kind, section, verdict, pass, attempt:, draft_model: @draft.draft_model)
    matched = solve_matched(kind, section, verdict) unless verdict.is_a?(String)
    @demand_judgments[kind.key] = DemandJudgment.from_pass(kind: kind, verdict: verdict, matched: matched)
    chain(kind).record(section, verdict, matched, pass.merge(draft_model: draft_model), attempt: attempt)
    matched
  end

  def chain(kind) = @chains.fetch(kind.key)

  def with_solve(outcome, matched)
    matched.nil? ? outcome : outcome.merge(solve_matched: outcome.fetch(:solve_matched, []) + [ matched ])
  end

  def settled(kind, verdict, matched)
    return verdict unless REJECT_SOLVE_MISMATCH_BELOW_PRINCIPAL && matched == false && !verdict.reject?
    return verdict if rung_for(kind) == JudgeVerdict::SOLVE_MISMATCH_TOLERATED_AT

    JudgeVerdict.new(status: :reject, principle: "underdetermined", solve: verdict.solve)
  end

  def rung_for(kind) = @draft.kind_rungs.fetch(kind.key)

  def judge_with_fallback(kind, section)
    started  = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    provider = @providers.call
    options = { rung: rung_for(kind), locked: @draft.difficulty.locked?(kind) }
    verdict = own_judgment(provider, kind, section, options)
    verdict = section_judgment(provider, kind, section, options) unless verdict&.reject?
    [ verdict, elapsed_ms(started), provider.judge_identity.call ]
  rescue JudgeVerdict::Invalid, ProviderError, *AiService::INFRASTRUCTURE_ERRORS => e
    raise if abort_on_provider_failure?(e)

    reason = AiService.judge_fallback_reason(e)
    Rails.logger.warn("[judge_fallback] user=#{@user.id} section=#{kind.key} reason=#{reason}#{fallback_detail(e)}")
    [ reason, elapsed_ms(started), (provider&.judge_identity&.call || {}).merge(unsolved_detail: refusal_message(e)) ]
  end

  def demand_enabled?(kind, section)
    !@finding && !@draft.plan.is_a?(ImmediateFindingPlan) &&
      DemandJudgment.supported?(kind, section, mode: kind.demand_mode(@draft.plan))
  end

  def own_judgment(provider, kind, section, options)
    provider.judge_section.call(@user, kind, section, **options) if @finding && kind.judge_variant(section)
  end

  def section_judgment(provider, kind, section, options)
    options = options.merge(prior_finding_artifact: @finding.prior_artifact) if @finding
    options = options.merge(immediate: true) if @draft.plan.is_a?(ImmediateFindingPlan)
    options = options.merge(assess_demand: true, demand_mode: kind.demand_mode(@draft.plan)) if demand_enabled?(kind, section)
    verdict = provider.judge_section.call(@user, kind, section, **options)
    @finding ? verified_finding(section, verdict) : verdict
  end

  def verified_finding(section, verdict)
    return JudgeVerdict.new(status: :reject, principle: "scope_mismatch") unless @finding.matches?(section, verdict)

    @finding_target = @finding.sidecar(section, verdict.finding_quote)
    verdict
  end

  def fallback_detail(error)
    message = refusal_message(error) || truncation_message(error)
    message ? ": #{message}" : ""
  end

  def truncation_message(error) = (error.message if error.is_a?(ProviderError::TruncatedResponseError))

  def refusal_message(error)
    error.message.truncate(REFUSAL_DETAIL_LIMIT) if error.is_a?(JudgeVerdict::Invalid)
  end

  def retry_section(kind, concept, cause)
    result = @providers.call.retry_section.call(@draft, kind, concept, cause)
    result.is_a?(Hash) ? Retry.new(section: result, draft_model: nil) : result
  rescue ProviderError::UnusableSectionError => e
    Rails.logger.warn("[judge_retry_unusable] user=#{@user.id} section=#{kind.key}: #{e.message}")
    RefusedRetry.new(cause: e.retry_cause)
  rescue ProviderError, *AiService::INFRASTRUCTURE_ERRORS => e
    raise if abort_on_provider_failure?(e)

    Rails.logger.warn("[judge_retry_failed] user=#{@user.id} section=#{kind.key}: #{e.message}")
    nil
  end

  def abort_on_provider_failure?(error)
    return true if @draft.plan.is_a?(ImmediateFindingPlan) && error.is_a?(ProviderError)

    case error
    when ProviderError::CredentialCheckError, ProviderError::ModelUnavailableError then true
    when ProviderError::AuthenticationError, ProviderError::BillingError, ProviderError::UnsupportedRouteError then @explicit_routes
    else false
    end
  end

  def elapsed_ms(started)
    ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1_000).round
  end
end
