require "rails_helper"

RSpec.describe "Setup model catalogs", type: :request do
  let(:user) do
    User.create!(email: "catalog@example.com", track_chosen_at: Time.current).tap do |account|
      account.store_api_key("sk-proj-catalog-owner", provider: "openai")
      account.save!
    end
  end

  it "requires sign-in before listing or refreshing models" do
    get setup_model_catalogs_path, as: :json
    expect(response).to redirect_to(login_path)

    post refresh_setup_model_catalog_path(provider: "openai"), as: :json
    expect(response).to redirect_to(login_path)
  end

  it "reads only a matching connection and never returns credentials or claims" do
    other = User.create!(email: "other-catalog@example.com")
    ProviderModelCatalog.create!(user: other, provider: "gemini", credential_revision: SecureRandom.uuid,
      entries: [ { "id" => "another-accounts-model" } ], last_success_at: Time.current)
    ProviderModelCatalog.create!(user: user, provider: "openai", credential_revision: SecureRandom.uuid,
      entries: [ { "id" => "obsolete-private-model" } ], last_success_at: Time.current)
    login_as(user)

    get setup_model_catalogs_path, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.headers.fetch("Cache-Control")).to include("no-store")
    expect(response.parsed_body.fetch("catalogs")).to contain_exactly(hash_including("provider" => "openai", "entries" => []))
    expect(response.body).not_to match(/another-accounts-model|obsolete-private-model|sk-proj|credential_revision|refresh_claim/)
  end

  it "returns compatible and unverified entries for the current connection" do
    entries = [
      { "id" => "supported-model", "status" => "compatible", "routes" => { "generation" => {} }, "public_evidence" => { "source" => "rubyllm" } },
      { "id" => "newly-listed-model", "status" => "unverified" },
      { "id" => "formerly-supported-model", "status" => "compatible", "retires_on" => Date.yesterday.iso8601, "routes" => { "generation" => {} } }
    ]
    ProviderModelCatalog.create!(user: user, provider: "openai", credential_revision: user.provider_credential_revision("openai"),
      entries: entries, last_success_at: Time.current)
    login_as(user)

    get setup_model_catalogs_path, as: :json

    expect(response).to have_http_status(:ok)
    presented = response.parsed_body.fetch("catalogs").sole.fetch("entries")
    expect(presented).to eq([
      { "id" => "supported-model", "status" => "compatible", "responsibilities" => [ "generation" ] },
      { "id" => "newly-listed-model", "status" => "unverified", "responsibilities" => [] },
      { "id" => "formerly-supported-model", "status" => "retired", "responsibilities" => [], "reason" => "retired" }
    ])
  end

  it "refreshes only the signed-in account's saved provider" do
    login_as(user)
    expect(RefreshProviderModelCatalogJob).to receive(:request).with(user_id: user.id, provider: "openai", manual: true).and_return(:queued)

    post refresh_setup_model_catalog_path(provider: "openai"), params: { user_id: user.id + 1 }, as: :json

    expect(response).to have_http_status(:accepted)
    expect(response.parsed_body).to eq("status" => "queued")
  end

  it "discards the old catalog and queues refresh only after storing a new revision" do
    old_revision = user.provider_credential_revision("openai")
    catalog = ProviderModelCatalog.create!(user: user, provider: "openai", credential_revision: old_revision)
    login_as(user)
    expect(RefreshProviderModelCatalogJob).to receive(:request).with(user_id: user.id, provider: "openai") do
      expect(User.find(user.id).provider_credential_revision("openai")).not_to eq(old_revision)
      expect(ProviderModelCatalog.exists?(catalog.id)).to be(false)
      :queued
    end

    patch setup_path, params: { api_key: "sk-proj-replaced-owner" }

    expect(response).to redirect_to(root_path)
  end

  it "removes the catalog when the owning credential is removed" do
    catalog = ProviderModelCatalog.create!(user: user, provider: "openai", credential_revision: user.provider_credential_revision("openai"))
    login_as(user)

    delete setup_key_path(provider: "openai")

    expect(response).to redirect_to(setup_path)
    expect(ProviderModelCatalog.exists?(catalog.id)).to be(false)
  end

  it "refuses to refresh an unsaved provider" do
    login_as(user)
    expect(RefreshProviderModelCatalogJob).not_to receive(:request)

    post refresh_setup_model_catalog_path(provider: "gemini"), as: :json

    expect(response).to have_http_status(:not_found)
  end
end
