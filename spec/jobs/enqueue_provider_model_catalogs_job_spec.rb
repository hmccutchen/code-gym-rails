require "rails_helper"

RSpec.describe EnqueueProviderModelCatalogsJob do
  include ActiveJob::TestHelper
  include AuthHelpers

  self.use_transactional_tests = false

  let(:legacy) { User.create!(email: "catalog-legacy@example.com", provider: "openai",
    api_keys: { "openai" => "sk-legacy", "anthropic" => "sk-ant-legacy" }) }
  let(:fresh) { User.create!(email: "catalog-fresh@example.com", provider: "openai", api_keys: { "openai" => "sk-fresh" }) }
  let(:secondary) { User.create!(email: "catalog-secondary@example.com", provider: "openai",
    api_keys: { "openai" => "sk-primary", "anthropic" => "sk-ant-secondary" },
    provider_credential_revisions: { "anthropic" => SecureRandom.uuid }) }

  after do
    User.where(email: %w[catalog-legacy@example.com catalog-fresh@example.com catalog-secondary@example.com])
      .find_each { |user| AccountDeletion.call(user) }
    clear_enqueued_jobs
  end

  it "discovers saved providers by their hand-out slot without refreshing current snapshots" do
    legacy_id = legacy.id
    [ fresh, secondary ].each do |owner|
      RefreshProviderModelCatalogJob.request(user_id: owner.id, provider: "openai")
      entry = ProviderModelCatalog.for_connection(owner.reload, "openai")
      entry.update!(entries: [], refresh_status: "ready", last_success_at: Time.current)
    end
    clear_enqueued_jobs

    now = Time.current.beginning_of_hour
    discovered = []
    4.times do |slot|
      travel_to(now + (slot * 15 + 7).minutes) do
        described_class.perform_now
        expect(enqueued_jobs.map { |job| job[:args].first.fetch("user_id") % 4 }).to all(eq(slot))
      end
      discovered.concat(enqueued_jobs.map { |job| job[:args].first.values_at("user_id", "provider") })
      clear_enqueued_jobs
    end

    expect(discovered).to contain_exactly([ legacy_id, "openai" ], [ legacy_id, "anthropic" ], [ secondary.id, "anthropic" ])
  end

  it "does not let a keyless trial exhaust the bootstrap batch" do
    stub_const("EnqueueProviderModelCatalogsJob::BATCH_SIZE", 1)
    stub_const("EnqueueProviderModelCatalogsJob::SLOTS_PER_HOUR", 1)
    trial = create_trial_user(provider: "openai", house_key: "sk-house-test-key")
    owner = create_user_with_key(email: "catalog-bootstrap@example.com")

    travel_to(Time.current.change(min: 7)) do
      expect { described_class.perform_now }.to have_enqueued_job(RefreshProviderModelCatalogJob)
        .with(user_id: owner.id, provider: "anthropic", revision: kind_of(String))
    end
  ensure
    invite = trial&.invite_code
    [ trial, owner ].compact.each { |user| AccountDeletion.call(user) }
    invite&.destroy!
  end
end
