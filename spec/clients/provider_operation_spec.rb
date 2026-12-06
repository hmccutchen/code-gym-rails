require "rails_helper"

RSpec.describe "Purpose routing in one provider operation" do
  let(:owner) do
    User.create!(email: "operation@example.com", provider: "openai",
      api_keys: { "openai" => "sk-proj-route-test", "anthropic" => "sk-ant-route-test", "gemini" => "AIzaRouteTest" })
  end

  def record_transport(adapter, calls, header:)
    allow_any_instance_of(adapter).to receive(:build_connection).and_wrap_original do |method|
      reply = provider_success_body(adapter)
      method.call.tap do |connection|
        connection.builder.adapter(:test) do |stub|
          stub.post(adapter::API_URL) do |env|
            calls << [ adapter.provider_key, env.request_headers.fetch(header) ]
            [ 200, {}, reply ]
          end
        end
      end
    end
  end

  it "uses the captured draft, judge and grade connections across child clients" do
    calls = []
    record_transport(OpenaiService, calls, header: "Authorization")
    record_transport(ClaudeService, calls, header: "x-api-key")
    record_transport(GeminiService, calls, header: "x-goog-api-key")
    operation = ProviderRoute.build_service(owner, responsibility_providers: { judging: "anthropic", grading: "gemini" })

    %w[generate_exercise retry_section judge_section review_response].each do |purpose|
      client = operation.send(:fresh_service)
      client.send(:call_and_log, owner, AiService.request_for(purpose, system: "s", prompt: "p"))
    end

    expect(calls).to eq([
      [ "openai", "Bearer sk-proj-route-test" ], [ "openai", "Bearer sk-proj-route-test" ],
      [ "anthropic", "sk-ant-route-test" ], [ "gemini", "AIzaRouteTest" ]
    ])
    expect(owner.api_usages.order(:id).pluck(:purpose, :provider)).to eq([
      %w[generate_exercise openai], %w[retry_section openai], %w[judge_section anthropic], %w[review_response gemini]
    ])
    expect(operation.review_grading_provider.provider_key).to eq("gemini")
  end

  it "refuses to construct an alternate route without that provider's own key" do
    owner.update!(api_keys: { "openai" => "sk-proj-route-test" })

    expect { ProviderRoute.build_service(owner, responsibility_providers: { judging: "anthropic" }) }
      .to raise_error(SetupError, /stored key/)
  end
end
