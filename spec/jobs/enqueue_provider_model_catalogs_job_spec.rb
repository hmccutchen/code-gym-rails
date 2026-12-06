require "rails_helper"

RSpec.describe EnqueueProviderModelCatalogsJob do
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  let!(:legacy) { User.create!(email: "catalog-legacy@example.com", provider: "openai",
    api_keys: { "openai" => "sk-legacy", "anthropic" => "sk-ant-legacy" }) }
  let!(:fresh) { User.create!(email: "catalog-fresh@example.com", provider: "openai", api_keys: { "openai" => "sk-fresh" }) }
  let!(:secondary) { User.create!(email: "catalog-secondary@example.com", provider: "openai",
    api_keys: { "openai" => "sk-primary", "anthropic" => "sk-ant-secondary" },
    provider_credential_revisions: { "anthropic" => SecureRandom.uuid }) }

  after do
    [ legacy, fresh, secondary ].each { |user| AccountDeletion.call(user) }
    clear_enqueued_jobs
  end

  it "discovers saved providers by their hand-out slot without refreshing current snapshots" do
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

    expect(discovered).to contain_exactly([ legacy.id, "openai" ], [ legacy.id, "anthropic" ], [ secondary.id, "anthropic" ])
  end
end
