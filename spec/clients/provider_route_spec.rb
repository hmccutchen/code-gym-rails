require "rails_helper"

RSpec.describe "Learner provider routes" do
  let(:user) { stored_owner("router@example.com", "sk-proj-routing-test") }
  let(:request) { AiService.request_for("duck_thread", system: "s", prompt: "p") }
  let(:requests) { [] }

  def stored_owner(email, key)
    User.create!(email: email, provider: "openai", api_keys: { "openai" => key })
  end

  def perform(service, owner: user) = service.send(:call_and_log, owner, request)

  def transport(service, body: provider_success_body(OpenaiService), &before_reply)
    connection = service.instance_variable_get(:@conn)
    connection.builder.adapter(:test) do |stub|
      stub.post(OpenaiService::API_URL) do |env|
        requests << env.request_headers["Authorization"]
        before_reply ? before_reply.call : [ 200, {}, body ]
      end
    end
    service
  end

  it "records a reported model independently of the exact ID sent" do
    body = JSON.parse(provider_success_body(OpenaiService)).merge("model" => "gpt-version-snapshot")
    service = transport(AiService.for(user), body: body.to_json)

    perform(service)

    expect(requests).to eq([ "Bearer sk-proj-routing-test" ])
    expect(user.api_usages.sole).to have_attributes(provider: "openai", requested_model: service.model_for("duck_thread"),
                                                    model: "gpt-version-snapshot")
  end

  it "refuses a different owner's request without sending it" do
    service = transport(AiService.for(user))
    stranger = stored_owner("other-routing@example.com", "sk-proj-other-test")

    expect { perform(service, owner: stranger) }.to raise_error(SetupError)
    expect(requests).to be_empty
  end

  it "keeps two interleaved services on their respective accounts and credentials" do
    other = stored_owner("other-routing@example.com", "sk-proj-other-test")
    other_service = transport(AiService.for(other))
    service = transport(AiService.for(user)) do
      perform(other_service, owner: other)
      [ 200, {}, provider_success_body(OpenaiService) ]
    end

    perform(service)

    expect(requests).to eq([ "Bearer sk-proj-routing-test", "Bearer sk-proj-other-test" ])
    expect([ user, other ].map { |owner| owner.api_usages.sole.provider }).to eq(%w[openai openai])
  end

  it "checks the captured credential before an operation's next child sends" do
    child = transport(AiService.for(user).send(:fresh_service))
    fresh = User.find(user.id)
    fresh.with_lock do
      fresh.store_api_key("sk-proj-replaced-test", provider: "openai")
      fresh.save!
    end

    expect { perform(child) }.to raise_error(ProviderError::CredentialChangedError)
    expect(requests).to be_empty
    expect(user.api_usages.count).to eq(0)
  end

  it "checks credential removal between attempts without dropping the first attempt's usage" do
    allow_any_instance_of(Faraday::Retry::Middleware).to receive(:sleep)
    service = transport(AiService.for(user)) do
      fresh = User.find(user.id)
      fresh.with_lock do
        fresh.remove_api_key("openai")
        fresh.save!
      end
      [ 503, {}, "{}" ]
    end

    expect { perform(service) }.to raise_error(ProviderError::CredentialChangedError)
    expect(requests).to eq([ "Bearer sk-proj-routing-test" ])
    expect(user.api_usages.sole).to have_attributes(provider: "openai", requested_model: service.model_for("duck_thread"))
  end

  it "refuses to send with the credential of a deleted account" do
    service = transport(AiService.for(user))
    AccountDeletion.call(user)

    expect { perform(service) }.to raise_error(ProviderError::CredentialChangedError)
    expect(requests).to be_empty
    expect(ApiUsage.where(user_id: user.id)).to be_empty
  end

  it "withholds a failed owner lookup before the first send and writes no usage" do
    service = transport(AiService.for(user))
    detail = "Private connection details"
    allow(User).to receive(:uncached).and_raise(ActiveRecord::ConnectionNotEstablished, detail)

    expect { perform(service) }.to raise_error(ProviderError::CredentialCheckError) do |error|
      expect(error.message).not_to include(detail)
      expect(error.cause).to be_nil
    end
    expect(requests).to be_empty
    expect(user.api_usages).to be_empty
  end

  it "keeps one unknown-usage row when the owner lookup fails before a retry" do
    allow_any_instance_of(Faraday::Retry::Middleware).to receive(:sleep)
    detail = "Private checkout details"
    service = transport(AiService.for(user)) do
      allow(User).to receive(:uncached).and_raise(ActiveRecord::ConnectionTimeoutError, detail)
      [ 503, {}, "{}" ]
    end

    expect { perform(service) }.to raise_error(ProviderError::CredentialCheckError) do |error|
      expect(error.message).not_to include(detail)
      expect(error.cause).to be_nil
      expect(error.class.leaves_tokens_unknown?).to be(true)
    end
    expect(requests).to eq([ "Bearer sk-proj-routing-test" ])
    expect(user.api_usages.sole).to have_attributes(provider: "openai", requested_model: service.model_for("duck_thread"),
                                                    tokens_in: 0, tokens_out: 0, cost_usd: nil)
  end
end
