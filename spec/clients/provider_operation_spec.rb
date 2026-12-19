require "rails_helper"

RSpec.describe "Explicit AI model routing" do
  include LiveSolveHelpers
  let(:owner) do
    User.create!(email: "explicit-routes@example.com", provider: "openai", api_keys: {
      "openai" => "sk-proj-explicit-key", "anthropic" => "sk-ant-explicit-key", "gemini" => "AIzaExplicitTest"
    }, ai_model_preferences: { "default" => { "provider" => "openai", "model" => "future-openai" },
                               "overrides" => { "judging" => { "provider" => "anthropic", "model" => "future-claude" },
                                                "grading" => { "provider" => "gemini", "model" => "future-gemini" } } })
  end
  let(:requests) { [] }

  def install_transport(adapter, headers, &reply_with)
    allow_any_instance_of(adapter).to receive(:build_connection).and_wrap_original do |method|
      method.call.tap do |connection|
        connection.builder.adapter(:test) do |stub|
          stub.post(adapter::API_URL) do |env|
            requests << [ adapter.provider_key, env.request_headers.fetch(headers), JSON.parse(env.body) ]
            reply_with ? reply_with.call : [ 200, {}, provider_success_body(adapter) ]
          end
        end
      end
    end
  end

  def install_catalog(provider, model, routes)
    owner.with_lock do
      key = owner.api_keys.fetch(provider)
      active_provider = owner.provider
      owner.store_api_key(key, provider: provider)
      owner.use_provider(active_provider)
      owner.save!
    end
    ProviderModelCatalog.create!(user: owner, provider: provider, credential_revision: owner.provider_credential_revision(provider),
      entries: [ { "id" => model, "name" => model, "status" => "compatible", "routes" => routes } ],
      last_success_at: Time.current)
  end

  def call(service, purpose)
    request = AiService.request_for(purpose, system: "s", prompt: "p")
    service.send(:call_and_log, owner, request)
  end

  it "refuses to draft when an explicit judge has no positive catalog evidence" do
    install_catalog("openai", "future-openai", { "generation" => { "effort" => "none" } })
    service = AiService.for(owner)

    expect(ExerciseDraft).not_to receive(:call)
    expect { service.generate_judged_exercise(owner) }.to raise_error(SetupError)
    expect(owner.api_usages).to be_empty
  end

  it "dispatches captured purposes to exact providers, models and controls" do
    install_transport(OpenaiService, "Authorization")
    install_transport(ClaudeService, "x-api-key")
    install_transport(GeminiService, "x-goog-api-key")
    install_catalog("openai", "future-openai", { "generation" => { "effort" => "none" }, "assistance" => {} })
    install_catalog("anthropic", "future-claude", { "judging" => { "effort" => "low", "thinking" => { "type" => "between_tools" } } })
    install_catalog("gemini", "future-gemini", { "grading" => { "thinking_level" => "low" } })
    service = AiService.for(owner)

    %w[generate_exercise retry_section judge_section assess_difficulty duck_thread].each do |purpose|
      call(service.send(:fresh_service), purpose)
    end

    expect(requests).to match([
      [ "openai", "Bearer sk-proj-explicit-key", a_hash_including("model" => "future-openai", "reasoning" => { "effort" => "none" }) ],
      [ "openai", "Bearer sk-proj-explicit-key", a_hash_including("model" => "future-openai") ],
      [ "anthropic", "sk-ant-explicit-key", a_hash_including("model" => "future-claude", "thinking" => { "type" => "between_tools" }) ],
      [ "gemini", "AIzaExplicitTest", a_hash_including("model" => "future-gemini", "generation_config" => a_hash_including("thinking_level" => "low")) ],
      [ "openai", "Bearer sk-proj-explicit-key", a_hash_including("model" => "future-openai", "store" => false) ]
    ])
    expect(requests.last.last).not_to have_key("reasoning")
    expect(owner.api_usages.order(:id).pluck(:purpose, :provider, :requested_model)).to eq([
      %w[generate_exercise openai future-openai], %w[retry_section openai future-openai], %w[judge_section anthropic future-claude],
      %w[assess_difficulty gemini future-gemini], %w[duck_thread openai future-openai]
    ])
    expect(service.model_for("judge_section")).to eq("future-claude")
    expect(service.review_grading_provider.provider_key).to eq("gemini")
    expect(service.review_grading_provider.judges_prose).to be(false)
  end

  it "sends Gemini's typed stateless history for explicit assistance" do
    install_transport(GeminiService, "x-goog-api-key")
    owner.update!(ai_model_preferences: owner.ai_model_preferences.deep_merge(
      "overrides" => { "assistance" => { "provider" => "gemini", "model" => "future-gemini" } }))
    install_catalog("gemini", "future-gemini", { "assistance" => { "thinking_level" => "minimal" } })
    service = AiService.for(owner)
    history = [ { role: "user", content: "You: quoted text" }, { role: "assistant", content: "a question" } ]
    request = AiService.request_for("duck_thread", system: "stable context", prompt: "new turn", history: history)

    service.send(:call_and_log, owner, request)
    call(service, "duck_thread")

    expect(requests.first.last).to include(
      "model" => "future-gemini", "store" => false, "system_instruction" => "stable context",
      "input" => [
        { "type" => "user_input", "content" => [ { "type" => "text", "text" => "You: quoted text" } ] },
        { "type" => "model_output", "content" => [ { "type" => "text", "text" => "a question" } ] },
        { "type" => "user_input", "content" => [ { "type" => "text", "text" => "new turn" } ] }
      ]
    )
    expect(requests.last.last).to include("input" => "p", "store" => false)
  end

  it "lets a configured override work while an inherited route is unavailable" do
    install_transport(GeminiService, "x-goog-api-key")
    install_catalog("gemini", "future-gemini", { "grading" => { "thinking_level" => "low" } })
    service = AiService.for(owner)

    expect { call(service, "duck_thread") }.to raise_error(SetupError)
    call(service, "assess_difficulty")

    expect(requests.sole.first).to eq("gemini")
    expect(owner.api_usages.sole.provider).to eq("gemini")
  end

  it "keeps an invalid explicit override from using the compatible default" do
    install_transport(OpenaiService, "Authorization")
    owner.update!(ai_model_preferences: owner.ai_model_preferences.deep_merge(
      "overrides" => { "assistance" => { "provider" => "openai", "model" => "invalid id" } }))
    install_catalog("openai", "future-openai", { "assistance" => {} })

    expect { call(AiService.for(owner), "duck_thread") }.to raise_error(SetupError::ModelRoute) do |error|
      expect(error).to have_attributes(reason: :invalid_target, purpose: "duck_thread")
    end
    expect(requests).to be_empty
  end

  it "refuses another owner's request even when the explicit binding is usable" do
    install_transport(OpenaiService, "Authorization")
    install_catalog("openai", "future-openai", { "assistance" => {} })
    stranger = User.create!(email: "explicit-stranger@example.com")
    request = AiService.request_for("duck_thread", system: "s", prompt: "p")

    expect { AiService.for(owner).send(:call_and_log, stranger, request) }.to raise_error(SetupError)
    expect(requests).to be_empty
    expect(ApiUsage.where(user_id: [ owner.id, stranger.id ])).to be_empty
  end

  it "does not charge again after a selected model becomes unavailable during the operation" do
    install_transport(OpenaiService, "Authorization")
    install_catalog("openai", "future-openai", { "assistance" => {} })
    service = AiService.for(owner)
    call(service, "duck_thread")
    catalog = ProviderModelCatalog.find_by!(user: owner, provider: "openai")
    catalog.update!(entries: [])

    expect { call(service, "duck_thread") }.to raise_error(ProviderError::CredentialCheckError)
    expect(requests.size).to eq(1)
    expect(owner.api_usages.count).to eq(1)
  end

  it "sends the private check to the selected judge only once even on a retryable HTTP error" do
    install_catalog("anthropic", "future-claude", { "judging" => { "thinking" => { "type" => "disabled" } } })
    install_transport(ClaudeService, "x-api-key") { [ 503, {}, '{"error":{"message":"PRIVATE"}}' ] }
    service = AiService.for(owner)
    expect(Rails.logger).not_to receive(:error).with(/PRIVATE/)

    expect { service.check_reference(owner, ExerciseSection::SystemDesign, FakeService::SystemDesign::INDEPENDENT) }
      .to raise_error(ProviderError) do |error|
        expect(error.message).not_to include("PRIVATE")
        expect(error).to have_attributes(provider: "anthropic", purpose: "judge_section")
      end
    expect(requests.map(&:first)).to eq([ "anthropic" ])
    expect(owner.api_usages.sole).to have_attributes(purpose: "judge_section", provider: "anthropic", requested_model: "future-claude", http_status: 503)
  end

  it "preserves the explicit judge's authentication error after a successful draft" do
    install_catalog("openai", "future-openai", { "generation" => { "effort" => "none" } })
    install_catalog("anthropic", "future-claude", { "judging" => { "thinking" => { "type" => "disabled" } } })
    install_transport(OpenaiService, "Authorization") do
      prompt = requests.last.last.fetch("input").last.fetch("content")
      [ 200, {}, provider_success_body(OpenaiService, text: FakeService::REPLIES.fetch("generate_exercise").call(prompt)) ]
    end
    install_transport(ClaudeService, "x-api-key") { [ 401, {}, "{}" ] }
    pin_code_review_mode(:application_code)
    context = PracticeGeneration.capture(owner, date: Date.current)

    expect { AiService.for(owner).generate_judged_exercise(owner, schedule_context: context) }
      .to raise_error(ProviderError::AuthenticationError) do |error|
        expect(error).to have_attributes(provider: "anthropic", purpose: "judge_section")
      end
    expect(requests.map(&:first)).to eq(%w[openai anthropic])
    expect(owner.api_usages.pluck(:purpose, :provider, :failure)).to contain_exactly(
      [ "generate_exercise", "openai", nil ], [ "judge_section", "anthropic", "authentication" ])
  end

  it "attributes malformed draft JSON to the selected provider and purpose" do
    owner.update!(ai_model_preferences: { "default" => { "provider" => "anthropic", "model" => "future-claude" } })
    install_catalog("anthropic", "future-claude", { "generation" => {}, "judging" => { "thinking" => { "type" => "disabled" } } })
    install_transport(ClaudeService, "x-api-key") { [ 200, {}, provider_success_body(ClaudeService, text: "{ PRIVATE REPLY") ] }

    allow(Rails.logger).to receive(:warn).and_call_original
    expect { AiService.for(owner).generate_judged_exercise(owner) }
      .to raise_error(ProviderError::InvalidResponseError) do |error|
        expect(error).to have_attributes(provider: "anthropic", purpose: "generate_exercise")
      end
    expect(Rails.logger).to have_received(:warn).with(a_string_including("[provider_failure]", "provider=anthropic", 'model="[FILTERED]"', "http_status=200", "failure=invalid_response")).once
    expect(Rails.logger).not_to have_received(:warn).with(a_string_matching(/future-|explicit-key|AIzaExplicitTest|PRIVATE REPLY/))
    expect(owner.api_usages.sole).to have_attributes(provider: "anthropic", purpose: "generate_exercise")
  end

  it "logs terminal ingest from an alternative generation route with private model redaction" do
    install_catalog("gemini", "future-gemini", { "generation" => { "thinking_level" => "low" } })
    owner.update!(ai_model_preferences: owner.ai_model_preferences.deep_merge(
      "overrides" => { "generation" => { "provider" => "gemini", "model" => "future-gemini" } }))
    install_transport(GeminiService, "x-goog-api-key") { [ 200, {}, provider_success_body(GeminiService, text: "{}") ] }
    logged = []
    allow(Rails.logger).to receive(:warn) { |line| logged << line }
    service = AiService.for(owner)

    expect { ExerciseDraft.call(owner, language: "ruby_rails", provider: service.exercise_draft_provider) }
      .to raise_error(ProviderError::InvalidResponseError) do |error|
        expect(error).to have_attributes(provider: "gemini", purpose: "generate_exercise")
      end
    expect(logged.grep(/provider_failure/)).to eq([
      '[provider_failure] subject="problem set" provider=gemini model="[FILTERED]" http_status=200 failure=invalid_response'
    ])
    expect(logged.join).not_to match(/future-|explicit-key|AIzaExplicitTest/)
    expect(requests.map(&:first)).to eq([ "gemini" ])
    expect(owner.api_usages.sole).to have_attributes(provider: "gemini", purpose: "generate_exercise", failure: nil)
  end

  it "logs a model boundary refusal from an alternative grading route safely" do
    install_catalog("gemini", "future-gemini", { "grading" => { "thinking_level" => "low" } })
    owner.update!(ai_model_preferences: owner.ai_model_preferences.deep_merge(
      "overrides" => { "grading" => { "provider" => "gemini", "model" => "future-gemini" } }))
    install_transport(GeminiService, "x-goog-api-key") { [ 200, {}, provider_success_body(GeminiService, text: '{"sound":"PRIVATE REPLY"}') ] }
    logged = []
    allow(Rails.logger).to receive(:warn) { |line| logged << line }

    expect { AiService.for(owner).explanation_reply(owner, concept: "N plus one", phrasing: "Explain", explanation: "PRIVATE INPUT") }
      .to raise_error(ProviderError::InvalidResponseError) do |error|
        expect(error).to have_attributes(provider: "gemini", purpose: "explanation_reply")
      end
    expect(logged.grep(/provider_failure/)).to eq([
      '[provider_failure] subject="explanation reply" provider=gemini model="[FILTERED]" http_status=200 failure=invalid_response'
    ])
    expect(logged.join).not_to match(/future-|explicit-key|AIzaExplicitTest|PRIVATE/)
    expect(requests.size).to eq(1)
    expect(owner.api_usages.sole).to have_attributes(provider: "gemini", purpose: "explanation_reply", failure: nil)
  end

  it "attributes a decoded but unusable reference to the selected assistance route" do
    install_catalog("gemini", "future-gemini", { "assistance" => {} })
    owner.update!(ai_model_preferences: owner.ai_model_preferences.deep_merge(
      "overrides" => { "assistance" => { "provider" => "gemini", "model" => "future-gemini" } }))
    install_transport(GeminiService, "x-goog-api-key") { [ 200, {}, provider_success_body(GeminiService, text: '{"tagline":"PRIVATE REPLY"}') ] }

    allow(Rails.logger).to receive(:warn).and_call_original
    expect { AiService.for(owner).generate_concept_reference(owner, "memoization", "ruby_rails") }
      .to raise_error(ProviderError::InvalidResponseError) do |error|
        expect(error).to have_attributes(provider: "gemini", purpose: "generate_concept_reference")
      end
    expect(Rails.logger).to have_received(:warn).with(a_string_including("[provider_failure]", "provider=gemini", 'model="[FILTERED]"', "http_status=200", "failure=invalid_response")).once
    expect(Rails.logger).not_to have_received(:warn).with(a_string_matching(/future-|explicit-key|AIzaExplicitTest|PRIVATE REPLY/))
    expect(owner.api_usages.sole).to have_attributes(provider: "gemini", purpose: "generate_concept_reference")
  end

  it "fences a rotated judge credential before paying to draft" do
    install_catalog("openai", "future-openai", { "generation" => { "effort" => "none" } })
    install_catalog("anthropic", "future-claude", { "judging" => { "effort" => "low" } })
    service = AiService.for(owner)
    owner.with_lock do
      owner.store_api_key("sk-ant-other-judge", provider: "anthropic")
      owner.save!
    end

    expect(ExerciseDraft).not_to receive(:call)
    expect { service.generate_judged_exercise(owner) }.to raise_error(ProviderError::CredentialChangedError) do |error|
      expect(error).to have_attributes(provider: "anthropic", purpose: "judge_section")
    end
    expect(owner.api_usages).to be_empty
  end

  it "records definitive model denial, redacts its body and prevents another paid attempt" do
    install_transport(OpenaiService, "Authorization") do
      [ 404, {}, { error: { code: "model_not_found", message: "secret model future-openai" } }.to_json ]
    end
    install_catalog("openai", "future-openai", { "assistance" => {} })
    service = AiService.for(owner)
    allow(Rails.logger).to receive(:error).and_call_original
    allow(Rails.logger).to receive(:warn).and_call_original

    expect { call(service, "duck_thread") }.to raise_error(ProviderError::ModelUnavailableError) do |error|
      expect(error).to have_attributes(provider: "openai", purpose: "duck_thread", http_status: 404)
      expect(error.message).not_to include("future-openai")
    end

    expect(Rails.logger).not_to have_received(:error).with(/future-openai/)
    expect(Rails.logger).not_to have_received(:warn).with(/future-openai/)
    expect(ProviderModelCatalog.entry_for(owner, "openai", "future-openai")).to include("status" => "unavailable")
    expect { call(AiService.for(owner), "duck_thread") }.to raise_error(SetupError::ModelRoute)
    expect(requests.size).to eq(1)
    expect(owner.api_usages.sole).to have_attributes(provider: "openai", requested_model: "future-openai", failure: "provider_error")
  end

  it "keeps catalog evidence on an ambiguous inference 404" do
    install_transport(OpenaiService, "Authorization") { [ 404, {}, '{"error":{"code":"other_denial"}}' ] }
    install_catalog("openai", "future-openai", { "assistance" => {} })

    expect { call(AiService.for(owner), "duck_thread") }.to raise_error(ProviderError, /OpenAI API error 404/)

    expect(ProviderModelCatalog.entry_for(owner, "openai", "future-openai")).to include("status" => "compatible")
  end

  it "keeps credentials, private model IDs and fingerprints out of operation inspection" do
    install_catalog("openai", "future-openai", { "assistance" => {} })
    service = AiService.for(owner)

    expect(service.inspect).not_to include("future-openai", "sk-proj-explicit-key")
    operation = service.instance_variable_get(:@provider_operation)
    expect(operation.inspect).not_to include("future-openai", "sk-proj-explicit-key", owner.provider_credential_identity("openai").last)
  end

  it "permits optional review prose only for the exact approved Claude controls" do
    owner.update!(ai_model_preferences: owner.ai_model_preferences.deep_merge(
      "overrides" => { "judging" => { "model" => "claude-sonnet-5-5" } }))
    install_catalog("anthropic", "claude-sonnet-5-5", { "judging" => { "effort" => "high", "thinking" => { "type" => "between_tools" } } })

    expect(AiService.for(owner).review_grading_provider.judges_prose).to be(true)
    ProviderModelCatalog.find_by!(user: owner, provider: "anthropic").update!(entries: [
      { "id" => "claude-sonnet-5-5", "name" => "Sonnet", "status" => "compatible",
        "routes" => { "judging" => { "effort" => "low", "thinking" => { "type" => "between_tools" } } } }
    ])
    expect(AiService.for(owner).review_grading_provider.judges_prose).to be(false)
  end
end
