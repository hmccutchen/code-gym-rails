module JudgedGeneration::ReferenceChecks
  private

  def check_references(set, outcomes)
    checks = @draft.kinds.filter_map do |kind|
      section = set[kind.key]
      next unless section && kind.reference_check_guidance && PlantedKey.read(section)

      CallerZoneThread.start do
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        [ kind.key, reference_result(kind, section), elapsed_ms(started) ]
      end
    end
    checks.map(&:value).each do |key, result, latency|
      outcomes[key][:latency_ms] += latency
      outcomes[key][:reference_check] = result
      next if result == :keep

      set.delete(key)
      outcomes[key][:dropped] = true
      @finding_target = nil if @finding
    end
  end

  def reference_result(kind, section)
    @providers.call.check_reference.call(@user, kind, section) ? :keep : :reject
  rescue JudgeVerdict::Invalid, ProviderError, *AiService::INFRASTRUCTURE_ERRORS => error
    raise if abort_on_provider_failure?(error)

    Rails.logger.warn("[reference_check_failed] user=#{@user.id} section=#{kind.key} reason=#{AiService.judge_fallback_reason(error)}")
    :failed
  end
end
