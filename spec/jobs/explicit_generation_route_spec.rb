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

  let(:judge_error) do
    ProviderError::AuthenticationError.new("The saved key was rejected").tap do |error|
      error.provider = "anthropic"
      error.purpose = "judge_section"
    end
  end

  it "reports a rejected judge credential and does not attribute it to the legacy provider" do
    service = instance_double(AiService)
    allow(AiService).to receive(:for).with(user).and_return(service)
    allow(service).to receive(:generate_judged_exercise).and_raise(judge_error)

    2.times { described_class.perform_now(user_id: user.id) }

    expect(user.reload).to have_attributes(generating_since: nil, last_generation_failure_provider: "anthropic",
      generation_failure_route: hash_including("provider" => "anthropic", "model" => "current-judge", "responsibility" => "judging"))
    expect(user.generation_key_held?).to be(true)
  end

  context "when scheduled generation finds a recorded judge hold" do
    around { |example| travel_to(Time.utc(2026, 7, 13, 15)) { example.run } }

    before do
      user.with_lock do
        user.ensure_provider_credential_revision!("anthropic")
        KeyHold::AFTER.times { user.record_generation_failure!(judge_error) }
      end
    end

    it "skips generation while the hold matches the current judge route" do
      expect(AiService).not_to receive(:for)

      described_class.perform_now(user_id: user.id, scheduled: true)

      expect(user.reload).to have_attributes(generating_since: nil, last_generation_failure: "bad_key")
    end

    it "can start when the held judge model has changed" do
      user.update!(ai_model_preferences: user.ai_model_preferences.deep_merge("overrides" => { "judging" => { "model" => "next-judge" } }))
      expect(AiService).to receive(:for).with(user).and_raise(SetupError, "Fixture has no catalog")

      described_class.perform_now(user_id: user.id, scheduled: true)

      expect(user.reload).to have_attributes(generating_since: nil, last_generation_failure: "setup")
    end

    it "can start when the held judge credential revision is stale" do
      user.update_columns(provider_credential_revisions: user.provider_credential_revisions.merge("anthropic" => SecureRandom.uuid))
      expect(AiService).to receive(:for).with(user).and_raise(SetupError, "Fixture has no catalog")

      described_class.perform_now(user_id: user.id, scheduled: true)

      expect(user.reload).to have_attributes(generating_since: nil, last_generation_failure: "setup")
    end
  end

  def record_current_judge_failure
    user.with_lock do
      user.update!(ai_model_preferences: user.ai_model_preferences.deep_merge("overrides" => { "judging" => { "model" => "next-judge" } }))
      error = ProviderError::BillingError.new("Current judge has no credit")
      error.provider = "anthropic"
      error.purpose = "judge_section"
      user.record_generation_failure!(error)
    end
  end

  it "keeps the current route's failure when superseded generation fails later" do
    service = instance_double(AiService)
    allow(AiService).to receive(:for).with(user).and_return(service)
    allow(service).to receive(:generate_judged_exercise) do
      record_current_judge_failure
      raise ProviderError::AuthenticationError, "The previous judge refused the key"
    end

    described_class.perform_now(user_id: user.id)

    expect(user.reload).to have_attributes(last_generation_failure: "out_of_credit", last_generation_failure_provider: "anthropic",
      generation_account_failures: 1, last_generation_error: nil)
  end

  it "keeps the new explicit route's failure and hold count after a Provider-defaults call fails" do
    preferences = user.ai_model_preferences
    user.update!(ai_model_preferences: nil)
    service = instance_double(AiService)
    allow(AiService).to receive(:for).with(user).and_return(service)
    allow(service).to receive(:generate_judged_exercise) do
      user.with_lock do
        user.update!(ai_model_preferences: preferences)
        error = ProviderError::BillingError.new("The new draft route has no credit")
        error.provider = "openai"
        error.purpose = "generate_exercise"
        user.record_generation_failure!(error)
      end
      error = ProviderError::AuthenticationError.new("The previous draft call was refused")
      error.provider = "openai"
      error.purpose = "generate_exercise"
      raise error
    end

    described_class.perform_now(user_id: user.id)

    expect(user.reload).to have_attributes(generating_since: nil, last_generation_failure: "out_of_credit",
      last_generation_failure_provider: "openai", generation_account_failures: 1, last_generation_error: nil,
      generation_failure_route: hash_including("provider" => "openai", "model" => "current-draft", "responsibility" => "generation"))
  end

  it "keeps the current route's failure when a superseded replacement is rejected" do
    exercise = user.daily_exercises.create!(date: Date.current, generated_at: 1.hour.ago,
      problem_set: { "pattern" => { "question" => "Keep the original exercise" } })
    exercise.claim_regenerating!
    service = instance_double(AiService)
    allow(AiService).to receive(:for).with(user).and_return(service)
    allow(service).to receive(:generate_judged_exercise) do
      record_current_judge_failure
      raise ProviderError::AllSectionsRejectedError
    end

    RegenerateExerciseJob.perform_now(user_id: user.id, exercise_id: exercise.id)

    expect(exercise.reload.regenerating_since).to be_nil
    expect(user.reload).to have_attributes(last_generation_failure: "out_of_credit", last_generation_failure_provider: "anthropic",
      generation_account_failures: 1, last_generation_error: nil)
  end
end
