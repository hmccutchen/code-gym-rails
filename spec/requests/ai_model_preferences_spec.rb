require "rails_helper"

RSpec.describe "AI model preferences", type: :request do
  let(:owner) { User.create!(email: "model-settings@example.com", track_chosen_at: Time.current) }
  let(:everything) { AiModelPreferences::RESPONSIBILITIES.to_h { |role| [ role.to_s, {} ] } }
  let(:configured_default) { { "provider" => "openai", "model" => "available-model" } }

  def save_key(user, provider, key)
    user.with_lock do
      user.store_api_key(key, provider: provider)
      user.save!
    end
  end

  def catalog(user, provider, model, routes: everything, status: "compatible")
    ProviderModelCatalog.create!(user: user, provider: provider, credential_revision: user.provider_credential_revision(provider),
      entries: [ { "id" => model, "status" => status, "routes" => routes } ], last_success_at: Time.current)
  end

  def submit_settings(user = owner, **options)
    baseline = options.delete(:baseline) { AiModelPreferences.baseline(user) }
    patch "/setup/model_preferences", params: { model_preferences: { baseline: baseline, **options } }
  end

  def billing_failure(user)
    error = ProviderError::BillingError.new("No credit")
    error.provider = "openai"
    error.purpose = "generate_exercise"
    KeyHold::AFTER.times { user.record_generation_failure!(error) }
  end

  before { save_key(owner, "openai", "sk-proj-first") }

  it "requires sign-in" do
    patch "/setup/model_preferences", params: { model_preferences: { baseline: "fixture", reset: "1" } }

    expect(response).to redirect_to(login_path)
  end

  it "saves a default that supports every inherited responsibility without changing the saved provider" do
    catalog(owner, "openai", "available-model")
    login_as(owner)
    expect(AiService).not_to receive(:for)

    submit_settings(default: "openai:available-model")

    expect(response).to redirect_to(setup_path)
    expect(owner.reload).to have_attributes(
      ai_model_preferences: { "default" => configured_default }, provider: "openai", api_key: "sk-proj-first")
  end

  it "saves an atomic configuration with a separate judge and only persists explicit overrides" do
    catalog(owner, "openai", "available-model", routes: everything.except("judging"))
    save_key(owner, "anthropic", "sk-ant-judge")
    catalog(owner, "anthropic", "judge:dated", routes: everything.slice("judging"))
    login_as(owner)

    submit_settings(default: "openai:available-model", overrides: { grading: "", judging: "anthropic:judge:dated" })

    expect(response).to redirect_to(setup_path)
    expect(owner.reload.ai_model_preferences).to eq("default" => configured_default,
      "overrides" => { "judging" => { "provider" => "anthropic", "model" => "judge:dated" } })
  end

  it "loads a provider catalog once when the default and override use different models from it" do
    snapshot = catalog(owner, "openai", "available-model")
    snapshot.update!(entries: snapshot.entries + [
      { "id" => "judge-model", "status" => "compatible", "routes" => everything.slice("judging") }
    ])
    login_as(owner)
    expect(ProviderModelCatalog).to receive(:for_connection).with(owner, "openai").once.and_call_original

    submit_settings(default: "openai:available-model", overrides: { judging: "openai:judge-model" })

    expect(owner.reload.ai_model_preferences).to eq("default" => configured_default,
      "overrides" => { "judging" => { "provider" => "openai", "model" => "judge-model" } })
  end

  it "rejects an unsupported inherited responsibility without saving a partial configuration" do
    catalog(owner, "openai", "available-model", routes: everything.except("judging"))
    login_as(owner)

    submit_settings(default: "openai:available-model")

    expect(flash[:alert]).to eq(I18n.t("flash.ai_model_preferences.unavailable"))
    expect(owner.reload.ai_model_preferences).to be_nil
  end

  it "rejects an unverified override and leaves the existing configuration intact" do
    catalog(owner, "openai", "available-model")
    save_key(owner, "anthropic", "sk-ant-other")
    catalog(owner, "anthropic", "unverified-model", status: "unverified")
    original = { "default" => configured_default }
    owner.update!(ai_model_preferences: original)
    login_as(owner)

    submit_settings(default: "openai:available-model", overrides: { grading: "anthropic:unverified-model" })

    expect(flash[:alert]).to eq(I18n.t("flash.ai_model_preferences.unavailable"))
    expect(owner.reload.ai_model_preferences).to eq(original)
  end

  it "rejects a model listed for another owner" do
    other = User.create!(email: "other-model-settings@example.com")
    save_key(other, "openai", "sk-proj-other")
    catalog(other, "openai", "available-model")
    login_as(owner)

    submit_settings(default: "openai:available-model")

    expect(flash[:alert]).to eq(I18n.t("flash.ai_model_preferences.unavailable"))
    expect(owner.reload.ai_model_preferences).to be_nil
  end

  it "rejects unknown responsibility keys instead of dropping them and applying inheritance" do
    catalog(owner, "openai", "available-model")
    login_as(owner)

    submit_settings(default: "openai:available-model", overrides: { embeddings: "openai:available-model" })

    expect(flash[:alert]).to eq(I18n.t("flash.ai_model_preferences.invalid"))
    expect(owner.reload.ai_model_preferences).to be_nil
  end

  it "rejects an override array rather than silently clearing it" do
    catalog(owner, "openai", "available-model")
    login_as(owner)

    submit_settings(default: "openai:available-model", overrides: [ "openai:available-model" ])

    expect(flash[:alert]).to eq(I18n.t("flash.ai_model_preferences.invalid"))
    expect(owner.reload.ai_model_preferences).to be_nil
  end

  it "refuses to reset preferences using a baseline from before another tab's save" do
    catalog(owner, "openai", "available-model")
    login_as(owner)
    baseline = AiModelPreferences.baseline(owner)
    submit_settings(default: "openai:available-model", baseline: baseline)

    submit_settings(reset: "1", baseline: baseline)

    expect(flash[:alert]).to eq(I18n.t("flash.ai_model_preferences.stale"))
    expect(owner.reload.ai_model_preferences).to eq("default" => configured_default)
  end

  it "refuses to reset when another tab changes the provider advertised for that reset" do
    save_key(owner, "anthropic", "sk-ant-alternative")
    owner.update!(provider: "openai", ai_model_preferences: { "default" => configured_default })
    login_as(owner)
    baseline = AiModelPreferences.baseline(owner)

    patch setup_path, params: { provider: "anthropic" }
    expect(owner.reload).to have_attributes(provider: "anthropic", ai_model_preferences: { "default" => configured_default })

    submit_settings(reset: "1", baseline: baseline)

    expect(flash[:alert]).to eq(I18n.t("flash.ai_model_preferences.stale"))
    expect(owner.reload.ai_model_preferences).to eq("default" => configured_default)
  end

  it "refuses a stale target when the key was removed in another tab" do
    save_key(owner, "anthropic", "sk-ant-keep")
    catalog(owner, "openai", "available-model")
    login_as(owner)
    baseline = AiModelPreferences.baseline(owner)
    owner.with_lock do
      owner.remove_api_key("openai")
      owner.save!
    end

    submit_settings(default: "openai:available-model", baseline: baseline)

    expect(flash[:alert]).to eq(I18n.t("flash.ai_model_preferences.stale"))
    expect(owner.reload.ai_model_preferences).to be_nil
    expect(owner.stored_providers).to eq([ "anthropic" ])
  end

  it "rejects the previous snapshot after the same key is saved again" do
    catalog(owner, "openai", "available-model")
    login_as(owner)
    save_key(owner, "openai", "sk-proj-first")

    submit_settings(default: "openai:available-model")

    expect(flash[:alert]).to eq(I18n.t("flash.ai_model_preferences.unavailable"))
    expect(owner.reload.ai_model_preferences).to be_nil
  end

  it "clears the stale hold on an explicit reset without clearing a different provider's failure notice" do
    owner.update!(ai_model_preferences: { "default" => configured_default })
    billing_failure(owner)
    different_error = ProviderError::TimeoutError.new("Judge timed out")
    different_error.provider = "anthropic"
    owner.record_generation_failure!(different_error)
    login_as(owner)

    submit_settings(reset: "1")

    expect(owner.reload).to have_attributes(ai_model_preferences: nil, generation_account_failures: 0,
      generation_failure_route: nil, last_generation_failure_provider: "anthropic", last_generation_failure: "timeout")
    expect(ScheduledGeneration.users).to include(owner)
  end

  it "clears today's notice and hold when the failed generation model is replaced" do
    catalog(owner, "openai", "available-model")
    owner.update!(ai_model_preferences: { "default" => configured_default.merge("model" => "old-model") })
    billing_failure(owner)
    login_as(owner)

    submit_settings(default: "openai:available-model")

    expect(owner.reload).to have_attributes(generation_failure_route: nil, generation_account_failures: 0,
      last_generation_failure: nil, last_generation_error_date: nil)
  end

  it "clears today's setup failure after an unavailable generation model is replaced" do
    catalog(owner, "openai", "available-model")
    owner.update!(ai_model_preferences: { "default" => configured_default.merge("model" => "unavailable-model") })
    owner.record_generation_failure!(SetupError::ModelRoute.new(
      provider: "openai", purpose: "generate_exercise", reason: :unavailable))
    login_as(owner)

    submit_settings(default: "openai:available-model")

    expect(owner.reload.generation_failed_today?).to be(false)
    expect(owner.last_generation_failure).to be_nil
  end

  it "preserves the generation hold when only the learning assistance model changes" do
    catalog(owner, "openai", "available-model")
    save_key(owner, "anthropic", "sk-ant-assistance")
    catalog(owner, "anthropic", "assistance-model", routes: everything.slice("assistance"))
    owner.update!(ai_model_preferences: { "default" => configured_default })
    billing_failure(owner)
    login_as(owner)
    held_route = owner.generation_failure_route

    submit_settings(default: "openai:available-model", overrides: { assistance: "anthropic:assistance-model" })

    expect(owner.reload).to have_attributes(generation_failure_route: held_route,
      generation_account_failures: KeyHold::AFTER, last_generation_failure_provider: "openai")
    expect(owner.ai_model_preferences.fetch("overrides")).to have_key("assistance")
  end
end
