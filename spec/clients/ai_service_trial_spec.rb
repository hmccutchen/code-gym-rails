require "rails_helper"

# The request itself is unchanged on a trial; trial_isolation_spec holds that.
RSpec.describe "AiService on a trial", type: :model do
  let(:user) { create_trial_user(provider: "fake", cap: 2) }

  it "builds the provider on the house key and marks every usage row" do
    service = AiService.for(user)

    expect(service).to be_a(FakeService)
    expect(service.instance_variable_get(:@api_key)).to eq("fake-house-key")
    expect(service).to be_house_key

    service.duck_response(user, DailyExercise.new(problem_set: { "code_review" => { "question" => "q", "snippet" => "s" } }),
                          section: "code_review", message: "hi")
    expect(ApiUsage.last).to have_attributes(house_key: true, provider: "fake", purpose: "duck_thread")
  end

  it "refuses before the call once the account's cap is reached, writing no row" do
    service = AiService.for(user)
    2.times do
      ApiUsage.create!(user: user, purpose: "duck_thread", provider: "fake", house_key: true,
                       tokens_in: 1, tokens_out: 1, date: Date.current)
    end
    expect(service).not_to receive(:call)

    expect {
      service.send(:call_and_log, user, AiService::Request.build(purpose: "duck_thread", system: "s", prompt: "p"))
    }.to raise_error(ProviderError::TrialAllowanceError)
    expect(ApiUsage.count).to eq(2)
  end

  it "raises TrialEndedError from .for once the trial has ended" do
    travel_to(user.trial_ends_at + 1.hour) do
      expect { AiService.for(user) }.to raise_error(ProviderError::TrialEndedError)
    end
  end

  it "carries the credential kind into the services the review builds per section" do
    service = AiService.for(user)

    expect(service.send(:fresh_service)).to be_house_key
    expect(AiService.for(create_user_with_key).send(:fresh_service)).not_to be_house_key
  end

  it "never runs the gate for an own-key account" do
    owner = create_user_with_key
    service = AiService.for(owner)
    allow(service).to receive(:call).and_return(text: "ok", input_tokens: 1, output_tokens: 1, truncated: false)
    expect(TrialAllowance).not_to receive(:check!)

    service.send(:call_and_log, owner, AiService::Request.build(purpose: "duck_thread", system: "s", prompt: "p"))
    expect(ApiUsage.last).to have_attributes(house_key: false)
  end

  context "when an Anthropic trial call is eligible for transport retry" do
    let(:house_key) { "sk-ant-test-house-key" }
    let(:user) { create_trial_user(provider: "anthropic", house_key: house_key) }
    let(:service) { AiService.for(user) }
    let(:request) { AiService.request_for("duck_thread", system: "s", prompt: "p") }

    before { allow_any_instance_of(Faraday::Retry::Middleware).to receive(:sleep) }

    def unavailable_once
      keys = []
      connection = service.instance_variable_get(:@conn)
      connection.builder.adapter(:test) do |stub|
        stub.post(ClaudeService::API_URL) do |env|
          keys << env.request_headers["x-api-key"]
          if keys.one?
            yield
            [ 503, {}, "{}" ]
          else
            [ 200, {}, provider_success_body(ClaudeService) ]
          end
        end
      end
      keys
    end

    def expect_retry_stopped(keys)
      expect { service.send(:call_and_log, user, request) }.to raise_error(ProviderError::CredentialChangedError)
      expect(keys).to eq([ house_key ])
      expect(user.api_usages.sole).to have_attributes(house_key: true, provider: "anthropic", purpose: request.purpose,
                                                     requested_model: service.model_for(request.purpose),
                                                     tokens_in: 0, tokens_out: 0, cost_usd: nil)
    end

    it "does not retry after the trial expires" do
      keys = unavailable_once { travel_to(user.trial_ends_at + 1.second) }

      expect_retry_stopped(keys)
    ensure
      travel_back
    end

    it "does not retry with the previous house key after rotation" do
      keys = unavailable_once { stub_env(HouseKeys.variable("anthropic", "API_KEY") => "sk-ant-rotated-house-key") }

      expect_retry_stopped(keys)
    end
  end
end
