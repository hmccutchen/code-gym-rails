module ModelCompatibility
  HISTORY_LIMIT = 100
  PUBLIC_FACTS = %w[input_modalities output_modalities context_window max_output_tokens reasoning reasoning_options deprecated source].freeze

  def self.snapshot(provider, native_entries, public_entries:, endpoint_entries: nil, format_entries: nil, previous_entries: [], keep_ids: [], today: Time.current.utc.to_date)
    adapter = AiProvider.find(provider)
    policy = adapter&.model_compatibility
    raise ArgumentError, "Unsupported provider catalog" unless policy

    previous = previous_entries.index_by { |entry| entry.fetch("id") }
    rows = native_entries.map do |native|
      id = native.fetch("id")
      old = previous.delete(id) || {}
      public = public_entries&.[](id)
      evidence = public ? public.slice(*PUBLIC_FACTS) : old.fetch("public_evidence", {})
      endpoint = endpoint_entries.nil? ? old["endpoint_evidence"] : endpoint_entries[id]
      format = format_entries.nil? ? old["format_evidence"] : format_entries[id]
      compatibility = policy.new(adapter, native, evidence, endpoint: endpoint, format: format).project
      entry = compatibility.merge("id" => id, "name" => native["name"] || public&.[]("name") || (old["name"] unless public) || id,
        "public_evidence" => evidence.presence, "endpoint_evidence" => endpoint, "format_evidence" => format, "pricing" => public ? public["pricing"] : old["pricing"],
        "source_updated_at" => public ? public["source_updated_at"] : old["source_updated_at"]).compact
      publish(entry, previous: old, today: today)
    end

    rows + missing(previous, keep_ids: keep_ids, today: today)
  end

  def self.effective_status(entry, today: Time.current.utc.to_date)
    return "unavailable" unless entry
    return "retired" if entry["retires_on"] && entry["retires_on"] <= today.iso8601

    entry.fetch("status")
  end

  def self.usable_route(entry, responsibility, today: Time.current.utc.to_date)
    usable_routes(entry, today: today)[responsibility.to_s]
  end

  def self.available_responsibilities(entry, today: Time.current.utc.to_date)
    usable_routes(entry, today: today).keys
  end

  def self.usable_routes(entry, today:)
    return {} unless effective_status(entry, today: today) == "compatible"

    entry.fetch("routes")
  end

  def self.missing(previous, keep_ids:, today:)
    (keep_ids.filter_map { |id| previous.delete(id) } + previous.values).first(HISTORY_LIMIT).map do |entry|
      publish(entry, previous: entry, today: today, missing: true)
    end
  end

  def self.publish(entry, previous:, today:, missing: false)
    return inactive(entry, "retired") if effective_status(entry, today: today) == "retired"
    return inactive(entry, "unavailable", reason: "access_denied") if previous["reason"] == "access_denied"
    return inactive(entry, "unavailable") if missing

    entry
  end

  def self.inactive(entry, status, reason: status)
    entry.merge("status" => status, "reason" => reason, "routes" => {})
  end

  private_class_method :usable_routes, :missing, :publish, :inactive
end
