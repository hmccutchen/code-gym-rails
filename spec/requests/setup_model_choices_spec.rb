require "rails_helper"

RSpec.describe "Model choices on Setup", type: :request do
  let(:user) do
    User.create!(email: "setup-models@example.com", track_chosen_at: Time.current).tap do |account|
      account.store_api_key("sk-proj-setup-model-secret", provider: "openai")
      account.save!
    end
  end

  let(:full_routes) { AiModelPreferences::RESPONSIBILITIES.index_with { {} }.stringify_keys }

  def save_catalog(entries, last_success_at: Time.current, refresh_status: "ready")
    ProviderModelCatalog.create!(user: user, provider: "openai", credential_revision: user.provider_credential_revision("openai"),
      entries: entries, last_success_at: last_success_at, refresh_status: refresh_status, last_attempt_at: Time.current)
  end

  def setup_models
    login_as(user)
    get setup_path
    expect(response).to have_http_status(:ok)
    expect(Nokogiri::HTML(response.body).at_css("#ai-models")).to be_present
    Nokogiri::HTML(response.body)
  end

  it "shows one default select and keeps optional responsibility overrides collapsed" do
    save_catalog([
      { "id" => "standard-1", "name" => "Standard One", "status" => "compatible", "routes" => full_routes },
      { "id" => "draft-1", "name" => "Draft One", "status" => "compatible", "routes" => { "generation" => {} } },
      { "id" => "not-checked", "status" => "unverified" }
    ])

    page = setup_models

    expect(page.at_css("#provider-choice")).to be_present
    expect(page.at_css('#ai-models label[for="model_preferences_default"]').text).to eq("Default model")
    expect(page.at_css('#model_preferences_default option[value="openai:standard-1"]').text).to eq("GPT · Standard One · standard-1")
    expect(page.at_css('#model_preferences_default option[value="openai:draft-1"]').text).to include("Requires")
    expect(page.at_css('#model_preferences_default option[value="openai:not-checked"]')).to be_nil
    overrides = page.at_css("#model-overrides")
    expect(overrides).not_to have_attribute("open")
    expect(overrides.css("select").size).to eq(AiModelPreferences::RESPONSIBILITIES.size)
    expect(overrides.at_css('#model_preferences_overrides_judging option[value=""]').text).to eq("Use default")
    expect(overrides.at_css('#model_preferences_overrides_judging option[value="openai:draft-1"]')).to be_nil
    expect(page.at_css("#ai-models [name='model_preferences[baseline]']")["value"]).to be_present
    expect(response.body).not_to include("sk-proj-setup-model-secret", "credential_revision")
  end

  it "keeps a removed model selected and permits an explicit reset" do
    user.update!(ai_model_preferences: {
      "default" => { "provider" => "anthropic", "model" => "removed-model" },
      "overrides" => { "generation" => { "provider" => "openai", "model" => "standard-1" } }
    })
    save_catalog([ { "id" => "standard-1", "name" => "Standard One", "status" => "compatible", "routes" => full_routes } ])

    page = setup_models

    expect(page.at_css("#provider-choice")).to be_nil
    expect(page.at_css("#saved-keys .card-tag")).to be_nil
    current = page.at_css('#model_preferences_default option[value="anthropic:removed-model"]')
    expect(current.text).to include("Unavailable")
    expect(current).to have_attribute("selected")
    expect(current).not_to have_attribute("disabled")
    expect(page.at_css("#model-overrides").text).to include("Standard One", "Unavailable")
    expect(page.at_css('#ai-models button[name="model_preferences[reset]"]')).to have_attribute("formnovalidate")
  end

  it "keeps a usable stale catalog separate from model and price availability" do
    last_success_at = ProviderModelCatalog::FRESH_FOR.ago - 1.hour
    save_catalog([
      { "id" => "standard-1", "status" => "compatible", "routes" => full_routes,
        "pricing" => { "input_per_million" => 0.035, "output_per_million" => 1.10 } },
      { "id" => "not-checked", "status" => "unverified" },
      { "id" => "gone", "status" => "unavailable" },
      { "id" => "retired", "status" => "retired" }
    ], last_success_at: last_success_at, refresh_status: "temporary")

    page = setup_models

    expect(page.at_css('#model_preferences_default option[value="openai:standard-1"]')).not_to have_attribute("disabled")
    info = page.at_css("#model-catalogs")
    expect(info.text).to include("out of date", "The capabilities Coding Gym needs could not be confirmed", "Unavailable", "Retired", "Price unavailable", "$0.035", "$1.10")
    expect(Time.iso8601(info.at_css("time")["datetime"]).to_i).to eq(last_success_at.to_i)
    expect(info.at_css("form")["action"]).to eq(refresh_setup_model_catalog_path(provider: "openai", format: :html))
    expect(response.headers.fetch("Cache-Control")).to include("no-store")
  end
end
