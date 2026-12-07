module AiModelChoicesHelper
  def ai_model_options(catalogs, target:, responsibility: nil)
    options = catalogs.flat_map do |provider, catalog|
      Array(catalog&.entries).filter_map { |entry| ai_model_option(provider, entry, responsibility: responsibility) }
    end

    selected = AiModelPreferences.control_value(target)
    if selected.present? && options.none? { |_, value| value == selected }
      provider, model = target.values_at("provider", "model")
      entry = ai_model_entry(catalogs, provider, model)
      options << [ ai_model_status_label(ai_model_target_name(entry, provider, model), ai_model_unavailable_status(entry)), selected ]
    end
    options_for_select(options.sort_by(&:first), selected)
  end

  def ai_model_current_choice(catalogs, target, responsibility:, default_provider:, provider_defaults:)
    return t("ai_model_choices.current.provider_defaults", provider: AiProvider.label(default_provider)) if provider_defaults
    return t("ai_model_choices.current.missing") unless target

    provider, model = target.values_at("provider", "model")
    entry = ai_model_entry(catalogs, provider, model)
    name = ai_model_target_name(entry, provider, model)
    return name if ModelCompatibility.usable_route(entry, responsibility)

    ai_model_status_label(name, ai_model_unavailable_status(entry))
  end

  def ai_model_name(entry, model = entry.fetch("id"))
    name = entry&.fetch("name", model).presence || model
    return model if name == model

    t("ai_model_choices.model_name", name: name, model: model)
  end

  def ai_model_catalog_status(catalog, stale_ids:)
    return :refreshing if ProviderModelCatalog::WORKING.include?(catalog&.refresh_status)
    return :waiting unless catalog
    return :failed unless catalog.last_success_at
    return :stale if stale_ids.include?(catalog.id)

    :current
  end

  def ai_model_catalog_entry_status(entry)
    status = ModelCompatibility.effective_status(entry)
    return status unless status == "compatible"

    "deprecated" if entry["deprecated"]
  end

  def ai_model_price(entry)
    input, output = entry.fetch("pricing", {}).values_at("input_per_million", "output_per_million")
    return t("ai_model_choices.price_unavailable") unless input && output

    t("ai_model_choices.price", input: ai_model_price_value(input), output: ai_model_price_value(output))
  end

  private

  def ai_model_option(provider, entry, responsibility:)
    roles = ModelCompatibility.available_responsibilities(entry)
    return if roles.empty? || (responsibility && !roles.include?(responsibility.to_s))

    label = ai_model_target_name(entry, provider)
    label = ai_model_status_label(label, "deprecated") if entry["deprecated"]
    missing = AiModelPreferences::RESPONSIBILITIES.map(&:to_s) - roles if responsibility.nil?
    if missing&.any?
      label = t("ai_model_choices.requires_overrides", model: label, responsibilities: missing.map { |role| t("ai_model_choices.responsibilities.#{role}") }.to_sentence)
    end
    [ label, AiModelPreferences.control_value("provider" => provider, "model" => entry.fetch("id")) ]
  end

  def ai_model_entry(catalogs, provider, model)
    Array(catalogs[provider]&.entries).find { |entry| entry["id"] == model }
  end

  def ai_model_target_name(entry, provider, model = entry.fetch("id"))
    t("ai_model_choices.target", provider: AiProvider.label(provider), model: ai_model_name(entry, model))
  end

  def ai_model_unavailable_status(entry)
    status = ModelCompatibility.effective_status(entry)
    status == "compatible" ? "unavailable" : status
  end

  def ai_model_status_label(label, status)
    t("ai_model_choices.model_with_status", model: label, status: t("ai_model_choices.statuses.#{status}"))
  end

  def ai_model_price_value(rate)
    fraction = BigDecimal(rate.to_s).to_s("F").split(".").last
    number_to_currency(rate, precision: [ 2, fraction.length ].max)
  end
end
