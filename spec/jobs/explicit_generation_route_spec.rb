require "rails_helper"

RSpec.describe GenerateDailyExercisesJob, "with explicit model routes" do
  include LiveSolveHelpers
  let(:user) do
    User.create!(email: "generation-routes@example.com", provider: "openai", time_zone: "UTC",
      api_keys: { "openai" => "sk-proj-draft", "anthropic" => "sk-ant-judge" },
      ai_model_preferences: {
        "default" => { "provider" => "openai", "model" => "current-draft" },
        "overrides" => { "judging" => { "provider" => "anthropic", "model" => "current-judge" } }
      })
  end

  def catalog(provider, id, routes)
    user.with_lock { user.ensure_provider_credential_revision!(provider) }
    ProviderModelCatalog.create!(user: user, provider: provider, credential_revision: user.provider_credential_revision(provider),
      entries: [ { "id" => id, "status" => "compatible", "routes" => routes } ], last_success_at: Time.current)
  end

  def stub_inference(adapter, purpose, expected_model, turns:)
    allow_any_instance_of(adapter).to receive(:build_connection).and_wrap_original do |method|
      method.call.tap do |connection|
        connection.builder.adapter(:test) do |stub|
          stub.post(adapter::API_URL) do |env|
            request = JSON.parse(env.body)
            expect(request.fetch("model")).to eq(expected_model)
            prompt = request.fetch(turns).last.fetch("content")
            reply = FakeService::REPLIES.fetch(purpose).call(prompt)
            [ 200, {}, provider_success_body(adapter, text: reply) ]
          end
        end
      end
    end
  end

  it "commits a daily exercise drafted and independently judged by the two explicit providers" do
    pin_code_review_mode(:application_code)
    catalog("openai", "current-draft", "generation" => { "effort" => "none" })
    catalog("anthropic", "current-judge", "judging" => { "thinking" => { "type" => "disabled" } })
    stub_inference(OpenaiService, "generate_exercise", "current-draft", turns: "input")
    stub_inference(ClaudeService, "judge_section", "current-judge", turns: "messages")

    described_class.perform_now(user_id: user.id)

    expect(user.reload.generating_since).to be_nil
    expect(user.daily_exercises.sole.active_section_keys.size).to eq(1)
    expect(user.api_usages.pluck(:purpose, :provider, :requested_model)).to contain_exactly(
      %w[generate_exercise openai current-draft], %w[judge_section anthropic current-judge])
  end

  it "releases the daily claim with a setup failure when independent judging is unavailable" do
    catalog("openai", "current-draft", "generation" => { "effort" => "none" })
    expect(ExerciseDraft).not_to receive(:call)

    described_class.perform_now(user_id: user.id)

    expect(user.reload).to have_attributes(generating_since: nil, last_generation_failure: "setup",
      last_generation_failure_provider: "anthropic", generation_account_failures: 0)
    expect(user.daily_exercises).to be_empty
    expect(user.api_usages).to be_empty
  end

  it "reports a rejected judge credential and does not attribute it to the legacy provider" do
    judge_error = ProviderError::AuthenticationError.new("The saved key was rejected").tap do |error|
      error.provider = "anthropic"
      error.purpose = "judge_section"
    end
    service = instance_double(AiService)
    allow(AiService).to receive(:for).with(user).and_return(service)
    allow(service).to receive(:generate_judged_exercise).and_raise(judge_error)

    2.times { described_class.perform_now(user_id: user.id) }

    expect(user.reload).to have_attributes(generating_since: nil, last_generation_failure_provider: "anthropic",
      generation_failure_route: hash_including("provider" => "anthropic", "model" => "current-judge", "responsibility" => "judging"))
    expect(user.generation_key_held?).to be(true)
  end
end
