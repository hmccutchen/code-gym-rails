class ProblemSetIngest
  SERVER_STAMPS = %w[pitched_at eased source practice_adjustment support_mode].freeze
  REFERENCE_PROSE_FIELDS = %w[tagline explanation senior_lens].freeze

  Suggestion = Data.define(:bucket, :name)

  Unusable = Data.define(:key, :concept, :reason, :code, :failure) do
    def initialize(key:, concept:, reason:, code: nil, failure: nil) = super
  end

  KeyNote = Data.define(:key, :language, :outcome, :quotes)

  Result = Data.define(:problem_set, :suggested_concepts, :unusable_sections, :key_notes)

  def self.call(problem_set, language:, expected_keys:, daily:, code_review_source: nil, code_review_files: 1..1, code_review_mode: nil,
                pitched_at: nil, eased_for: {}, fixed_concepts: {}, assignments: {}, pr_review_target: nil, support_modes: {})
    new(problem_set, language: language, expected_keys: expected_keys, daily: daily, code_review_source: code_review_source,
        code_review_files: code_review_files, code_review_mode: code_review_mode, pitched_at: pitched_at, eased_for: eased_for,
        fixed_concepts: fixed_concepts, assignments: assignments, pr_review_target: pr_review_target, support_modes: support_modes).call
  end

  def self.prune_to_expected_keys(problem_set, expected_keys:)
    problem_set.deep_dup.slice(*expected_keys)
  end

  def initialize(problem_set, language:, expected_keys:, daily:, code_review_source: nil, code_review_files: 1..1,
                 code_review_mode: nil, pitched_at: nil, eased_for: {}, fixed_concepts: {}, assignments: {}, pr_review_target: nil,
                 support_modes: {})
    raise ArgumentError, "Invalid support mode" unless support_modes.all? { |key, mode| supported_mode?(key, mode) }

    @problem_set        = problem_set
    @language           = language
    @expected_keys      = expected_keys
    @daily              = daily
    @layout             = ExerciseSection.layout(daily: daily)
    @code_review_source = code_review_source
    @code_review_files  = code_review_files
    @code_review_mode   = code_review_mode
    @variant_kind       = ExerciseSection.ingest_variant_kind(mode: code_review_mode)
    @variant_target     = pr_review_target
    @pitched_at         = pitched_at
    @eased_for          = eased_for
    @fixed_concepts     = fixed_concepts
    @assignments        = assignments
    @support_modes      = support_modes
    @suggested_concepts = []
    @unusable_sections  = []
    @dropped_keys       = {}
  end

  def call
    reject_missing_sections!
    warn_unrequested_sections!
    prune_retry_extras!
    enforce_fixed_concepts!
    prune_unplanned_slots!
    validate_variant_scope! if intended_variant?
    format_code!
    reject_unusable_sections!
    normalize_variant_fields!
    clean_planted_keys!
    normalize_concepts!
    normalize_answer_scaffolds!
    drop_unusable_teaching_notes!
    normalize_diagrams!
    normalize_reference_prose!
    arrange_sections!
    strip_current_schemas!
    strip_server_stamps!
    ground_code_review!
    stamp_pitched_rungs!
    stamp_support_modes!

    Result.new(problem_set: @problem_set, suggested_concepts: @suggested_concepts, unusable_sections: @unusable_sections,
               key_notes: key_notes)
  end

  private

  def intended_variant? = @variant_kind && @expected_keys.include?(@variant_kind.key)

  def validate_variant_scope!
    key = @variant_kind.key
    unless resolved_keys.include?(key)
      raise ProviderError::InvalidResponseError, "#{key} variant requires an active slot"
    end

    return if @variant_kind.valid_ingest_variant_scope?(language: @language, rung: @pitched_at&.dig(key),
                                                        file_range: @code_review_files, source: @code_review_source,
                                                        target: @variant_target)

    raise ProviderError::InvalidResponseError, "#{key} variant does not match the planned scope"
  end

  def clean_planted_keys!
    @problem_set.each do |key, section|
      kind = ExerciseSection.find(key)
      next unless kind&.planted_key? && section.is_a?(Hash)

      cleaned = kind.normalize_planted_key(section)
      reason  = dropped_key_reason(kind, section, cleaned)
      @dropped_keys[key] = reason if reason
      PlantedKey.store!(section, (cleaned unless reason))
    end
  end

  def dropped_key_reason(kind, section, cleaned)
    return if cleaned.nil?
    return "too_long" if PlantedKey.too_long?(cleaned)

    kind.unusable_key_reason(section, cleaned, language: @language)
  end

  # Last, so the quote check reads the code as formatted and the schema the server stamped; winners only, the sample measured.
  def key_notes
    resolved_keys.filter_map do |key|
      kind = ExerciseSection.for(key)
      key_note(key, kind, @problem_set[key]) if kind.planted_key?
    end
  end

  def key_note(key, kind, section)
    return KeyNote.new(key: key, language: @language, outcome: @dropped_keys[key], quotes: nil) if @dropped_keys.key?(key)
    return KeyNote.new(key: key, language: @language, outcome: "missing", quotes: nil) if PlantedKey.read(section).nil?

    quotes = kind.quote_tally(section, language: @language)
    KeyNote.new(key: key, language: @language, outcome: quotes.unresolved? ? "quote_missing" : "ok", quotes: quotes)
  end

  def format_code!
    fields = @problem_set.flat_map do |key, section|
      next [] unless section.is_a?(Hash)

      ExerciseSection.for(key).code_fields.select { |field| section[field].is_a?(String) && section[field].present? }.map { |field| [ section, field ] }
    end
    formatted = CodeFormat.all(fields.map { |section, field| section[field] }, language: @language)
    fields.zip(formatted).each { |(section, field), code| section[field] = code }
  end

  def reject_missing_sections!
    missing = @expected_keys.reject { |key| ExerciseSection.present?(@problem_set, key) }
    return if missing.empty?

    raise ProviderError::InvalidResponseError,
          "Provider omitted intended section(s): #{missing.join(', ')}"
  end

  # JSON-serialized because the keys are provider-controlled, and a newline in one would forge a log line.
  def warn_unrequested_sections!
    unrequested = @problem_set.keys - @expected_keys
    return if unrequested.empty?

    Rails.logger.warn(
      "[unrequested_sections] provider returned section(s) the day did not intend: " \
      "#{unrequested.to_json} (intended: #{@expected_keys.to_json})"
    )
  end

  def prune_retry_extras!
    sibling_retry = @variant_kind && !intended_variant?
    return if @fixed_concepts.empty? && @assignments.empty? && !sibling_retry

    @problem_set = self.class.prune_to_expected_keys(@problem_set, expected_keys: @expected_keys)
  end

  def prune_unplanned_slots!
    return if resolved_slot_count <= ExerciseSection::MAX_SECTIONS

    @layout.each_value do |kinds|
      keys = kinds.map(&:key)
      @problem_set = @problem_set.except(*keys) if (keys & @expected_keys).empty?
    end
  end

  def resolved_slot_count
    @layout.values.count { |kinds| ExerciseSection.resolved_key(@problem_set, kinds) }
  end

  def reject_unusable_sections!
    pending = resolved_keys
    while (key = pending.shift)
      successor = reject_if_unusable(key)
      pending << successor if successor
    end
    return if resolved_keys.any?

    sole = @unusable_sections.sole if @unusable_sections.one?
    raise ProviderError::UnusableSectionError.new("No usable section left: #{@unusable_sections.map(&:reason).join('; ')}", code: sole&.code, failure: sole&.failure)
  end

  def reject_if_unusable(key)
    kind = ExerciseSection.for(key)
    options = { language: @language, file_range: @code_review_files, mode: @code_review_mode, support_mode: @support_modes[key] }
    options[:variant_target] = @variant_target if kind == @variant_kind
    kind.reject_unusable!(@problem_set[key], **options)
    nil
  rescue ProviderError::UnusableSectionError => e
    leave_out(key, e.message, e.code, e.failure)
  rescue ProviderError::InvalidResponseError => e
    leave_out(key, e.message, nil)
  end

  def leave_out(key, reason, code, failure = nil)
    @unusable_sections << Unusable.new(key: key, concept: usable_concept(key), reason: reason, code: code, failure: failure)
    @problem_set = @problem_set.except(key)
    ExerciseSection.resolved_key(@problem_set, slot_kinds_for(key))
  end

  def usable_concept(key)
    concept = @problem_set.dig(key, "concept")
    concept if ConceptVocabulary.for_section(key, @language).include?(concept)
  end

  def resolved_keys
    ExerciseSection.resolved_keys(@problem_set, daily: @daily)
  end

  def slot_kinds_for(key)
    @layout.values.find { |kinds| kinds.map(&:key).include?(key) }
  end

  # Before normalize_concepts!, which would pass a mismatched concept through or launder it to "other" silently.
  def enforce_fixed_concepts!
    @fixed_concepts.each do |key, concept|
      actual = @problem_set.dig(key, "concept")
      next if actual == concept

      raise ProviderError::InvalidResponseError,
            "Retry for #{key} returned concept #{actual.inspect}, not #{concept.inspect}"
    end
  end

  def normalize_concepts!
    @problem_set.each do |section_key, section|
      next unless section.is_a?(Hash) && section.key?("concept")

      original = section["concept"]
      next if ConceptVocabulary.for_section(section_key, @language).include?(original)

      section["concept"] = "other"
      @suggested_concepts << Suggestion.new(bucket: ConceptBucket.for(section_key, @language), name: original)
    end
  end

  def normalize_answer_scaffolds!
    @problem_set.each do |section_key, section_data|
      kind = ExerciseSection.find(section_key)
      next unless section_data.is_a?(Hash)

      unless kind&.scaffolded?
        section_data.delete("answer_scaffold")
        next
      end

      labels = kind.normalize_scaffold(section_data["answer_scaffold"])
      labels.any? ? section_data["answer_scaffold"] = labels : section_data.delete("answer_scaffold")
    end
  end

  def drop_unusable_teaching_notes!
    @problem_set.each do |section_key, section_data|
      next unless section_data.is_a?(Hash) && section_data.key?("teaching_note")

      note = section_data["teaching_note"]
      next if ExerciseSection.usable_teaching_note?(note)

      Rails.logger.warn("[teaching_note_dropped] section=#{section_key.to_json} #{teaching_note_drop_reason(note)}")
      section_data.delete("teaching_note")
    end
  end

  def teaching_note_drop_reason(note)
    note.is_a?(String) ? "reason=too_long length=#{note.length}" : "reason=not_text"
  end

  def normalize_diagrams!
    @problem_set.each do |section_key, section_data|
      next unless section_data.is_a?(Hash)

      keep_usable_diagram(section_data, allowed: ExerciseSection.find(section_key)&.diagrammable?)
      reference = section_data["reference"]
      keep_usable_diagram(reference, allowed: true) if reference.is_a?(Hash) && reference.key?("diagram")
    end
  end

  def normalize_reference_prose!
    @problem_set.each_value do |section_data|
      next unless section_data.is_a?(Hash) && section_data.key?("reference")
      next section_data.delete("reference") unless section_data["reference"].is_a?(Hash)

      reference = section_data["reference"]
      REFERENCE_PROSE_FIELDS.each { |field| reference.delete(field) if reference.key?(field) && !reference[field].is_a?(String) }
      keep_string_tradeoffs(reference) if reference.key?("tradeoffs")
    end
  end

  def keep_string_tradeoffs(reference)
    tradeoffs = reference["tradeoffs"].is_a?(Array) ? reference["tradeoffs"].grep(String).reject(&:blank?) : []
    tradeoffs.present? ? reference["tradeoffs"] = tradeoffs : reference.delete("tradeoffs")
  end

  def keep_usable_diagram(holder, allowed:)
    diagram = holder["diagram"]
    allowed && MermaidSource.usable?(diagram) ? holder["diagram"] = diagram.strip : holder.delete("diagram")
  end

  def strip_current_schemas!
    @problem_set.each_value do |section_data|
      section_data.delete("current_schema") if section_data.is_a?(Hash)
    end
  end

  def ground_code_review!
    return if @code_review_source.nil?
    return unless ExerciseSection.present?(@problem_set, "code_review")

    section = @problem_set["code_review"]
    section["scenario"] = @code_review_source.scenario
    section["source"]   = @code_review_source.id

    schema = @code_review_source.current_schema
    section["current_schema"] = schema if schema
  end

  # Every section, since an unrequested one can win its slot; runs before ground_code_review! restamps `source`.
  def strip_server_stamps!
    @problem_set.each_value { |section| section.except!(*SERVER_STAMPS) if section.is_a?(Hash) }
  end

  def normalize_variant_fields!
    variant_fields = ExerciseSection.all.flat_map(&:ingest_variant_fields)
    @problem_set.each do |key, section|
      next unless section.is_a?(Hash)

      if intended_variant? && key == @variant_kind.key
        section.except!(*(variant_fields - @variant_kind.ingest_variant_fields))
        @variant_kind.stamp_ingest_variant!(section)
      else
        section.except!(*variant_fields)
      end
    end
  end

  # Runs after normalize_concepts!, since `eased` depends on the concept the set will carry.
  def stamp_pitched_rungs!
    return if @pitched_at.nil?

    @problem_set.each do |key, section|
      next unless section.is_a?(Hash) && @pitched_at.key?(key)

      section["pitched_at"] = @pitched_at.fetch(key)
      if (adjustment = @assignments[key])
        mode = adjustment.fetch(:mode)
        raise ArgumentError, "Invalid practice adjustment" unless PracticeSchedule::Note::ADJUSTMENTS.include?(mode) &&
          adjustment.fetch(:eased) == (mode == "simplified")

        section["practice_adjustment"] = mode
        section["eased"] = true if adjustment.fetch(:eased)
      else
        section["eased"] = true if @eased_for.fetch(key, []).include?(section["concept"])
      end
    end
  end

  def supported_mode?(key, mode) = ExerciseSection.for(key).support_mode?(mode)

  def stamp_support_modes!
    @support_modes.each do |key, mode|
      section = @problem_set[key]
      section["support_mode"] = mode if section.is_a?(Hash)
    end
  end

  def arrange_sections!
    resolved_keys.each do |key|
      ExerciseSection.for(key).arrange!(@problem_set[key], support_mode: @support_modes[key])
    end
  end
end
