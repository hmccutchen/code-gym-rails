require "rails_helper"

RSpec.describe "Provider model routing schema migration" do
  let(:user) { User.create!(email: "model-routing-migration@example.com") }
  let(:catalog_attributes) do
    { user_id: user.id, provider: "openai", credential_revision: SecureRandom.uuid }
  end

  after do
    User.reset_column_information
    ApiUsage.reset_column_information
  end

  def connection = ActiveRecord::Base.connection

  def migrate(direction)
    require Rails.root.join("db/migrate/20261204120000_add_provider_model_routing_schema").to_s
    ActiveRecord::Migration.suppress_messages { AddProviderModelRoutingSchema.new.migrate(direction) }
  end

  def catalog
    @catalog ||= Class.new(ApplicationRecord) { self.table_name = "provider_model_catalogs" }
  end

  def insert_catalog(attributes)
    catalog.transaction(requires_new: true) { catalog.insert_all!([ attributes ]) }
  end

  def record_usage(user)
    ApiUsage.create!(user: user, date: Date.current, purpose: "generate_exercise",
      provider: "openai", model: "historical-model", tokens_in: 120, tokens_out: 45, cost_usd: "0.0123")
  end

  def legacy_user
    old_model = Class.new(ApplicationRecord) do
      self.table_name = "users"
      serialize :api_keys, coder: JSON
      encrypts :api_keys
    end
    old_model.create!(email: "legacy-model-routing@example.com", provider: "openai", api_keys: {
      "anthropic" => "sk-ant-migration-fixture", "openai" => "sk-proj-migration-fixture"
    })
  end

  it "round trips an old account's encrypted keys and usage with the new settings absent" do
    migrate(:down)
    User.reset_column_information
    ApiUsage.reset_column_information

    account = legacy_user
    recorded_usage = record_usage(User.find(account.id)).reload
    historical_usage = recorded_usage.attributes
    ciphertext = connection.select_value("SELECT api_keys FROM users WHERE id = #{account.id}")
    expect(ciphertext).not_to include("migration-fixture")

    migrate(:up)
    User.reset_column_information
    ApiUsage.reset_column_information

    expect(connection.select_value("SELECT api_keys FROM users WHERE id = #{account.id}")).to eq(ciphertext)
    expect(User.find(account.id)).to have_attributes(provider: "openai", api_keys: {
      "anthropic" => "sk-ant-migration-fixture", "openai" => "sk-proj-migration-fixture"
    }, ai_model_preferences: nil, provider_credential_revisions: nil, generation_failure_route: nil)
    expect(recorded_usage.reload.attributes).to eq(historical_usage.merge("requested_model" => nil))
    expect(catalog.count).to eq(0)
  end

  it "allows one catalog per owner and provider with an optional success snapshot" do
    insert_catalog(catalog_attributes)
    insert_catalog(catalog_attributes.merge(provider: "anthropic"))
    other_user = User.create!(email: "other-model-routing-migration@example.com")
    insert_catalog(catalog_attributes.merge(user_id: other_user.id))

    expect { insert_catalog(catalog_attributes) }.to raise_error(ActiveRecord::RecordNotUnique)
    expect(catalog.where(user_id: user.id, provider: "openai").sole).to have_attributes(
      entries: nil, last_success_at: nil, last_attempt_at: nil, refresh_claim: nil, refresh_status: nil)
  end

  it "enforces catalog ownership and a credential revision" do
    expect { insert_catalog(catalog_attributes.merge(user_id: -1)) }.to raise_error(ActiveRecord::InvalidForeignKey)
    expect { insert_catalog(catalog_attributes.merge(credential_revision: nil)) }.to raise_error(ActiveRecord::NotNullViolation)
  end

  it "refuses to roll back existing catalogs" do
    insert_catalog(catalog_attributes)

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration)
    expect(catalog.count).to eq(1)
  end

  {
    ai_model_preferences: { "default" => { "provider" => "openai", "model_id" => "selected-model" } },
    provider_credential_revisions: { "openai" => "94cbd84e-a865-472e-861e-20befefb0a53" },
    generation_failure_route: { "provider" => "openai" }
  }.each do |column, value|
    it "refuses to roll back existing #{column}" do
      user.update_columns(column => value)

      expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration)
      expect(user.reload.public_send(column)).to eq(value)
    end
  end

  it "refuses to roll back requested-model provenance" do
    usage = record_usage(user)
    usage.update_columns(requested_model: "configured-alias")

    expect { migrate(:down) }.to raise_error(ActiveRecord::IrreversibleMigration)
    expect(usage.reload.requested_model).to eq("configured-alias")
  end
end
