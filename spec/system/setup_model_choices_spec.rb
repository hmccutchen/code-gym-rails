require "rails_helper"

RSpec.describe "Choosing models on a phone", type: :system do
  let(:user) do
    create_fake_provider_user.tap do |account|
      account.store_api_key("sk-ant-model-settings-fixture", provider: "anthropic")
      account.store_api_key("sk-proj-model-settings-fixture", provider: "openai")
      account.use_provider("fake")
      account.save!
    end
  end

  def catalog(provider, model, routes)
    ProviderModelCatalog.create!(user: user, provider: provider, credential_revision: user.provider_credential_revision(provider),
      entries: [ { "id" => model, "status" => "compatible", "routes" => routes } ], last_success_at: Time.current, refresh_status: "ready")
  end

  it "saves a default and a collapsed optional judge override, then restores provider defaults" do
    catalog("openai", "draft-model", AiModelPreferences::RESPONSIBILITIES.index_with { {} }.stringify_keys)
    catalog("anthropic", "judge-model", { "judging" => {} })
    resize(390)
    visit_as(user)
    visit setup_path
    wait_for_js

    within "#ai-models" do
      expect(page).to have_no_select("Independent judging")
      expect(find_field("Default model").rect["height"]).to be >= 44
      select "GPT · draft-model", from: "Default model"
      find("#model-overrides summary").click
      select "Claude · judge-model", from: "Independent judging"
      expect(sideways_overflow).to eq(0)
      click_button "Save model choices"
    end

    expect(page).to have_current_path(setup_path)
    within "#ai-models" do
      expect(page).to have_select("Default model", selected: "GPT · draft-model")
      expect(page).to have_no_select("Independent judging")
      find("#model-overrides summary").click
      expect(page).to have_select("Independent judging", selected: "Claude · judge-model")
      click_button "Restore provider defaults"
    end
    expect(page).to have_css("#provider-choice")
    expect(user.reload.ai_model_preferences).to be_nil
  end
end
