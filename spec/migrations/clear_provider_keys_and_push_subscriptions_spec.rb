require "rails_helper"
require Rails.root.join("db/migrate/20261021090000_clear_provider_keys_and_push_subscriptions").to_s

RSpec.describe ClearProviderKeysAndPushSubscriptions do
  def migrate_up = ActiveRecord::Migration.suppress_messages { described_class.new.migrate(:up) }

  before { ActiveRecord::Base.connection.add_column(:users, :trial_ends_at, :datetime) }
  after { User.reset_column_information }

  let(:own_key) { User.create!(email: "own@example.com", provider: "gemini", api_keys: { "gemini" => "AIza-own" }) }
  let(:trial) do
    User.create!(email: "trial@example.com", provider: "gemini", api_keys: { "gemini" => "AIza-trial" }).tap do |user|
      ActiveRecord::Base.connection.execute("UPDATE users SET trial_ends_at = NOW() + INTERVAL '6 days' WHERE id = #{user.id}")
    end
  end

  it "clears every stored key and the provider it chose, without decrypting them" do
    ActiveRecord::Base.connection.execute(
      "UPDATE users SET api_keys = 'ciphertext the rotated keys cannot read' WHERE id = #{own_key.id}"
    )
    expect { User.find(own_key.id).api_keys }.to raise_error(ActiveRecord::Encryption::Errors::Decryption)

    migrate_up

    expect(own_key.reload.read_attribute_before_type_cast(:api_keys)).to be_nil
    expect(own_key.provider).to be_nil
  end

  it "keeps a trial account's provider, which picks its house key once its own key is gone" do
    trial
    migrate_up

    expect(trial.reload.provider).to eq("gemini")
    expect(trial.read_attribute_before_type_cast(:api_keys)).to be_nil
  end

  it "deletes every push subscription, since the new VAPID keys cannot reach them" do
    own_key.push_subscriptions.create!(endpoint: "https://push.example/1", p256dh_key: "p", auth_key: "a")

    expect { migrate_up }.to change(PushSubscription, :count).to(0)
  end
end
