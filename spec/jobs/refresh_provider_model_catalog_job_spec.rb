require "rails_helper"

RSpec.describe RefreshProviderModelCatalogJob do
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  let(:owner) { User.create!(email: "catalog-owner@example.com", provider: "openai", api_keys: { "openai" => "sk-catalog-owner" }) }
  let(:other) { User.create!(email: "catalog-other@example.com", provider: "openai", api_keys: { "openai" => "sk-catalog-other" }) }
  let(:legacy_model) { { "id" => "earlier-model", "status" => "unverified" } }
  let(:listed) { { "id" => "native-model", "status" => "unverified" } }

  before do
    allow(ModelDiscovery::PublicCatalog).to receive(:entries).and_return(nil)
    allow(ModelDiscovery::EndpointEvidence).to receive(:entries).and_return(nil)
    allow(ModelDiscovery::FormatEvidence).to receive(:entries).and_return(nil)
    allow(ModelCompatibility).to receive(:snapshot).and_return([ listed ])
  end

  after do
    User.where(email: [ "catalog-owner@example.com", "catalog-other@example.com" ]).find_each { |user| AccountDeletion.call(user) }
    clear_enqueued_jobs
  end

  def request(user = owner, **options)
    described_class.request(user_id: user.id, provider: "openai", **options)
  end

  def refresh(user = owner)
    described_class.perform_now(user_id: user.id, provider: "openai", revision: user.reload.provider_credential_revision("openai"))
  end

  def catalog(user = owner)
    ProviderModelCatalog.for_connection(user.reload, "openai")
  end

  it "creates a legacy revision, queues only identifiers, and never does inference to fetch a catalog" do
    expect(owner.provider_credential_revision("openai")).to be_nil
    expect { request }.to have_enqueued_job(described_class).on_queue("provider_calls")
    revision = owner.reload.provider_credential_revision("openai")
    expect(revision).to be_present
    expect(enqueued_jobs.last[:args].first).to include("user_id" => owner.id, "provider" => "openai", "revision" => revision)
    expect(enqueued_jobs.last[:args].to_s).not_to include(owner.api_key)
    expect(request).to eq(:busy)
    expect(ModelDiscovery).to receive(:list).with(provider: "openai", api_key: owner.api_key).once.and_yield.and_return([ { "id" => "native-model" } ])

    expect { 2.times { refresh } }.not_to change(ApiUsage, :count)

    expect(catalog).to have_attributes(entries: [ listed ], refresh_status: "ready", refresh_claim: nil)
    expect(catalog.last_success_at).to be_present
    expect(catalog.inspect).not_to include(listed.fetch("id"))
    expect(request).to eq(:current)
    expect(request(manual: true)).to eq(:cooldown)
  end

  it "publishes a usable route from a new exact native ID and positive public evidence" do
    model_id = "new-text-reasoner"
    stubs = Faraday::Adapter::Test::Stubs.new
    connection = Faraday.new { |faraday| faraday.adapter :test, stubs }
    allow(ModelDiscovery::Transport).to receive(:connection).and_return(connection)
    stubs.get("/v1/models") do |request|
      expect(request.url.host).to eq("api.openai.com")
      expect(request.request_headers["Authorization"]).to eq("Bearer #{owner.api_key}")
      [ 200, {}, { object: "list", data: [ { object: "model", id: model_id } ] }.to_json ]
    end
    allow(ModelDiscovery::PublicCatalog).to receive(:entries).and_return("openai" => { model_id => {
      "input_modalities" => [ "text" ], "output_modalities" => [ "text" ],
      "capabilities" => [ "structured_output", "reasoning" ], "source" => "rubyllm",
      "context_window" => 200_000, "max_output_tokens" => 64_000,
      "reasoning_options" => [ { "type" => "effort", "values" => %w[none low] } ]
    } })
    allow(ModelDiscovery::EndpointEvidence).to receive(:entries).with("openai").and_return(model_id => true)
    allow(ModelDiscovery::FormatEvidence).to receive(:entries).with("openai").and_return(model_id => "responses_json_object")
    expect(ModelCompatibility).to receive(:snapshot).and_call_original

    request
    refresh

    stubs.verify_stubbed_calls
    entry = ProviderModelCatalog.entry_for(owner.reload, "openai", model_id)
    expect(entry).to include("status" => "compatible")
    expect(ModelCompatibility.usable_route(entry, :generation)).to eq("effort" => "low")
    expect(ModelCompatibility.usable_route(entry, :judging)).to eq("effort" => "none")
  end

  it "reserves and enqueues only once when two requests arrive concurrently" do
    owner_id = owner.id
    start = Queue.new
    callers = Array.new(2) do
      Thread.new do
        start.pop(timeout: 5) || raise("timed out waiting to request a refresh")
        ActiveRecord::Base.connection_pool.with_connection do
          described_class.request(user_id: owner_id, provider: "openai", manual: true)
        end
      end
    end
    2.times { start << true }

    expect(callers.map(&:value)).to contain_exactly(:queued, :busy)
    expect(enqueued_jobs.size).to eq(1)
    expect(ProviderModelCatalog.where(user_id: owner_id).size).to eq(1)
  ensure
    callers&.each(&:join)
  end

  it "keeps a last good snapshot after native failure, with a bounded manual retry" do
    request
    allow(ModelDiscovery).to receive(:list).and_return([])
    allow(ModelCompatibility).to receive(:snapshot).and_return([ legacy_model ])
    refresh
    initial_success = catalog.last_success_at

    travel 5.minutes do
      expect(request(manual: true)).to eq(:queued)
      allow(ModelDiscovery).to receive(:list).and_raise(ModelDiscovery::Error.new("temporary"))
      refresh

      expect(catalog).to have_attributes(entries: [ legacy_model ], last_success_at: initial_success,
        refresh_status: "temporary", refresh_claim: nil)
      expect(request(manual: true)).to eq(:cooldown)
    end
  end

  it "never publishes onto a changed credential revision, including re-saving the same key" do
    request
    old_revision = owner.reload.provider_credential_revision("openai")
    allow(ModelDiscovery).to receive(:list) do
      owner.with_lock do
        owner.store_api_key(owner.api_key, provider: "openai")
        owner.save!
        ProviderModelCatalog.discard_outdated!(owner, provider: "openai")
      end
      [ { "id" => "native-model" } ]
    end
    expect(ModelCompatibility).not_to receive(:snapshot)

    refresh

    expect(owner.reload.provider_credential_revision("openai")).not_to eq(old_revision)
    expect(catalog).to be_nil
    expect(ProviderModelCatalog.where(user: owner)).to be_empty
  end

  it "keeps a definitive denial over an earlier in-flight list result" do
    request
    allow(ModelDiscovery).to receive(:list).and_return([])
    allow(ModelCompatibility).to receive(:snapshot).and_return([ listed.merge("status" => "compatible") ])
    refresh

    travel 5.minutes do
      expect(request(manual: true)).to eq(:queued)
      allow(ModelDiscovery).to receive(:list) do
        ProviderModelCatalog.mark_unavailable!(owner, "openai", listed.fetch("id"),
          credential_revision: owner.reload.provider_credential_revision("openai"))
        [ { "id" => listed.fetch("id") } ]
      end
      expect(ModelCompatibility).not_to receive(:snapshot)

      refresh

      expect(catalog).to have_attributes(refresh_status: "model_unavailable", refresh_claim: nil)
      expect(catalog.entries.first).to include("status" => "unavailable", "reason" => "access_denied", "routes" => {})
      expect(request(manual: true)).to eq(:cooldown)
    end
  end

  it "handles a transient database outage without leaking a backend error" do
    allow(ProviderCatalogRefresh).to receive(:request).and_raise(ActiveRecord::ConnectionNotEstablished, "untrusted diagnostic")
    expect(request).to eq(:temporary_failure)
  end

  it "does not reuse another account's key, revision, or snapshot" do
    request
    request(other)
    expect(ModelDiscovery).to receive(:list).with(provider: "openai", api_key: owner.api_key).once.and_yield.and_return([])
    expect(ModelDiscovery).to receive(:list).with(provider: "openai", api_key: other.api_key).once.and_yield.and_return([])

    described_class.perform_now(user_id: other.id, provider: "openai", revision: owner.reload.provider_credential_revision("openai"))
    expect(catalog(other).last_success_at).to be_nil
    refresh
    refresh(other)

    expect(catalog.user_id).to eq(owner.id)
    expect(catalog(other).user_id).to eq(other.id)
  end

  it "does not hold owner locks over provider I/O, redispatch twice, or recreate a deleted catalog" do
    request
    owner_id = owner.id
    revision = owner.reload.provider_credential_revision("openai")
    started = Queue.new
    proceed = Queue.new
    allow(ModelDiscovery).to receive(:list) do
      started << true
      proceed.pop(timeout: 5) || raise("timed out waiting to complete native listing")
      []
    end

    worker = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        described_class.perform_now(user_id: owner_id, provider: "openai", revision: revision)
      end
    end
    expect(started.pop(timeout: 5)).to be(true)
    described_class.perform_now(user_id: owner_id, provider: "openai", revision: revision)
    User.transaction do
      User.connection.execute("SET LOCAL lock_timeout = '500ms'")
      expect(AccountDeletion.call(owner).status).to eq(:deleted)
    end
    expect(ModelCompatibility).not_to receive(:snapshot)
    proceed << true
    worker.value

    expect(ModelDiscovery).to have_received(:list).once
    expect(ProviderModelCatalog.where(user_id: owner_id)).to be_empty
  ensure
    proceed << true if proceed && worker&.alive?
    worker&.join
  end

  it "recovers an abandoned reservation without accepting a second completed job" do
    request
    expect(request).to eq(:busy)
    travel 2.hours do
      expect(request).to eq(:queued)
      expect(ModelDiscovery).to receive(:list).once.and_return([])
      2.times { refresh }
      expect(catalog.refresh_status).to eq("ready")
    end
  end
end
