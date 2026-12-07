require "rails_helper"

RSpec.describe "Explicit model routes in signed-in requests", type: :request do
  let(:user) do
    User.create!(email: "browser-route@example.com", provider: "anthropic",
      api_keys: { "anthropic" => "sk-ant-legacy", "openai" => "sk-proj-explicit" },
      ai_model_preferences: { "default" => { "provider" => "openai", "model" => "fixture-responses-model" } })
  end

  let(:reference) do
    user.concept_references.create!(concept: "n_plus_one", language: "ruby_rails",
      tagline: "One query per row", explanation: "Load related rows together.", code_example: "Relation.includes(:other)", senior_lens: "Measure queries.")
  end

  it "opens a configured model for existing learning assistance even if the legacy provider differs" do
    user.with_lock { user.ensure_provider_credential_revision!("openai") }
    ProviderModelCatalog.create!(user: user, provider: "openai", credential_revision: user.provider_credential_revision("openai"),
      entries: [ { "id" => "fixture-responses-model", "status" => "compatible", "routes" => { "assistance" => { "effort" => "none" } } } ],
      last_success_at: Time.current)
    allow_any_instance_of(OpenaiService).to receive(:build_connection).and_wrap_original do |method|
      method.call.tap do |connection|
        connection.builder.adapter(:test) do |stub|
          stub.post(OpenaiService::API_URL) do |env|
            expect(env.request_headers["Authorization"]).to eq("Bearer sk-proj-explicit")
            expect(JSON.parse(env.body)).to include("model" => "fixture-responses-model", "store" => false)
            [ 200, {}, provider_success_body(OpenaiService, text: "Gather the records in one indexed lookup.") ]
          end
        end
      end
    end
    expect(ClaudeService).not_to receive(:new)
    login_as(user)

    post explain_differently_concept_reference_path(reference), as: :json

    expect(response).to have_http_status(:ok)
    expect(user.api_usages.sole).to have_attributes(provider: "openai", requested_model: "fixture-responses-model")
  end

  it "keeps History readable when all saved keys are removed from an explicitly configured account" do
    user.with_lock do
      user.stored_providers.each { |provider| user.remove_api_key(provider) }
      user.save!
    end
    login_as(user)

    get history_path

    expect(response).to have_http_status(:ok)
  end
end
