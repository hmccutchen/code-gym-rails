require "rails_helper"

RSpec.describe "per-purpose model routing" do
  let(:purposes_in_use) { CallProfiles::BY_PURPOSE.keys }

  # A usage row must name the model whose prices apply to it.
  [ ClaudeService, GeminiService, OpenaiService ].each do |service_class|
    it "reports the model #{service_class} routed each purpose to" do
      purposes = service_class::MODEL_FOR_PURPOSE.keys + [ "an_unlisted_purpose" ]

      purposes.each do |purpose|
        expected = service_class::MODEL_FOR_PURPOSE.fetch(purpose, service_class::DEFAULT_ROUTE)[:model]
        expect(result_for(service_class, purpose: purpose)[:model]).to eq(expected), "purpose #{purpose}"
      end
    end
  end

  it "prices every model ClaudeService routes a purpose to, with input and output above zero" do
    routed = (ClaudeService::MODEL_FOR_PURPOSE.values + [ ClaudeService::DEFAULT_ROUTE ]).map { |route| route[:model] }.uniq

    routed.each do |model|
      price = ClaudeService.price_for(model)
      expect(price).to be_a(AiService::Price), "#{model} has no entry in ClaudeService::PRICE_PER_MILLION"
      expect([ price.input, price.output ]).to all(be > 0), "#{model} has a zero input or output rate"
      expect(price.checked_on).to be_a(Date)
    end
  end

  it "prices usage for Anthropic keys only" do
    expect(AiProvider.all.select(&:prices_usage?)).to eq([ ClaudeService ])
  end

  [ ClaudeService, GeminiService, OpenaiService ].each do |service_class|
    it "answers which model #{service_class} routes each purpose to without making a call" do
      service = service_class.new("test-key")

      (service_class::MODEL_FOR_PURPOSE.keys + [ "an_unlisted_purpose" ]).each do |purpose|
        expected = service_class::MODEL_FOR_PURPOSE.fetch(purpose, service_class::DEFAULT_ROUTE)[:model]
        expect(service.model_for(purpose)).to eq(expected), "purpose #{purpose}"
      end
    end
  end

  it "names the fake provider's one model for every purpose, as its replies do" do
    expect(FakeService.new(nil).model_for("judge_section")).to eq("fake")
  end

  def result_for(service_class, **kwargs)
    service = service_class.new("test-key")
    conn = Faraday.new do |f|
      f.adapter :test do |stub|
        stub.post(service_class::API_URL) { [ 200, {}, provider_success_body(service_class) ] }
      end
    end
    service.instance_variable_set(:@conn, conn)
    call_provider(service, system: "sys", prompt: "p", **kwargs)
  end

  def posted_body(service_class, **kwargs)
    bodies = []
    service = service_class.new("test-key")
    conn = Faraday.new do |f|
      f.adapter :test do |stub|
        stub.post(service_class::API_URL) do |env|
          bodies << JSON.parse(env.body)
          [ 200, {}, provider_success_body(service_class) ]
        end
      end
    end
    service.instance_variable_set(:@conn, conn)
    call_provider(service, system: "sys", prompt: "p", **kwargs)
    bodies.sole
  end

  # An unlisted purpose falls back silently, so a misspelled key would route nothing.
  [ ClaudeService, GeminiService, OpenaiService ].each do |service_class|
    it "routes only purposes with a call profile for #{service_class}" do
      expect(service_class::MODEL_FOR_PURPOSE.keys - purposes_in_use).to be_empty
    end

    it "routes retry_section like generate_exercise for #{service_class}" do
      expect(service_class::MODEL_FOR_PURPOSE.fetch("retry_section"))
        .to eq(service_class::MODEL_FOR_PURPOSE.fetch("generate_exercise"))
    end

    it "sends #{service_class}'s default model for a purpose with no entry" do
      body = posted_body(service_class, purpose: "not_a_listed_purpose")

      expect(body["model"]).to eq(service_class::DEFAULT_ROUTE[:model])
    end
  end

  [ ClaudeService, GeminiService, OpenaiService ].each do |service_class|
    it "sends both learner-notes calls on #{service_class}'s default route, which can take a capped call" do
      %w[extract_learner_items explanation_reply].each do |purpose|
        expect(service_class::MODEL_FOR_PURPOSE).not_to have_key(purpose)
        body = posted_body(service_class, purpose: purpose, max_tokens: CallProfiles.fetch(purpose).fetch(:max_tokens))
        expect(body["model"]).to eq(service_class::DEFAULT_ROUTE[:model])
      end
    end
  end

  [ ClaudeService, GeminiService, OpenaiService ].each do |service_class|
    it "sends both recall calls on #{service_class}'s default route, which can take a capped call" do
      %w[generate_recall_question judge_recall_question].each do |purpose|
        expect(service_class::MODEL_FOR_PURPOSE).not_to have_key(purpose)
        body = posted_body(service_class, purpose: purpose, max_tokens: CallProfiles.fetch(purpose).fetch(:max_tokens))
        expect(body["model"]).to eq(service_class::DEFAULT_ROUTE[:model])
      end
    end
  end

  it "routes recall questions on an Anthropic key to Sonnet when the learner keeps the provider's default models" do
    expect(ClaudeService.new("test-key").model_for("generate_recall_question")).to eq("claude-sonnet-5-5")
    expect(ClaudeService.new("test-key").model_for("judge_recall_question")).to eq("claude-sonnet-5-5")
  end

  # The examples above call #call directly and would miss call_and_log dropping the purpose.
  it "routes the generation call made through call_and_log, not only a direct #call" do
    user     = User.create!(email: "routing@example.com", skill_level: "mid_level")
    bodies   = []
    service  = ClaudeService.new("sk-ant-test")
    connection = Faraday.new do |f|
      f.adapter :test do |stub|
        stub.post(ClaudeService::API_URL) do |env|
          bodies << JSON.parse(env.body)
          [ 200, {}, { "content" => [ { "type" => "text", "text" => FakeService::EXERCISE_PROBLEM_SET.to_json } ],
                       "usage" => { "input_tokens" => 1, "output_tokens" => 1 } }.to_json ]
        end
      end
    end
    service.instance_variable_set(:@conn, connection)

    ExerciseDraft.call(user, language: "ruby_rails", provider: service.exercise_draft_provider)

    expect(bodies.sole["model"]).to eq(ClaudeService::MODEL_FOR_PURPOSE.fetch("generate_exercise")[:model])
  end

  describe ClaudeService do
    it "routes judge_review to Sonnet 5.5 at an explicit high effort" do
      expect(ClaudeService::MODEL_FOR_PURPOSE.fetch("judge_review")).to eq(model: "claude-sonnet-5-5", effort: "high")
    end

    it "sends generation to Opus at medium effort" do
      body = posted_body(ClaudeService, purpose: "generate_exercise")

      expect(body["model"]).to eq("claude-opus-5-5")
      expect(body["output_config"]).to eq("effort" => "medium")
    end

    it "keeps review, duck, pseudocode translation and concept write-ups on the default model" do
      %w[review_response duck_thread pseudocode_translate generate_concept_reference generate_concept_ladder].each do |purpose|
        expect(ClaudeService::MODEL_FOR_PURPOSE).not_to have_key(purpose)
      end
    end

    it "sends the default route to Sonnet 5.5 at an explicit high effort" do
      body = posted_body(ClaudeService, purpose: "review_response")

      expect(body["model"]).to eq("claude-sonnet-5-5")
      expect(body["output_config"]).to eq("effort" => "high")
    end

    it "routes judge_section to Sonnet 5.5 at an explicit high effort" do
      body = posted_body(ClaudeService, purpose: "judge_section")

      expect(body["model"]).to eq("claude-sonnet-5-5")
      expect(body["output_config"]).to eq("effort" => "high")
    end

    # between_tools is rejected above high effort.
    it "keeps every between_tools route at high effort or below" do
      routes = ClaudeService::MODEL_FOR_PURPOSE.values + [ ClaudeService::DEFAULT_ROUTE ]
      routes.select { |route| ClaudeService::THINKING_OFF[route[:model]] == { type: "between_tools" } }.each do |route|
        expect([ nil, "low", "medium", "high" ]).to include(route[:effort])
      end
    end

    it "gives every non-generation route a thinking-off setting, since any of them may be capped" do
      generation = ClaudeService::MODEL_FOR_PURPOSE.values_at("generate_exercise", "retry_section")
      (ClaudeService::MODEL_FOR_PURPOSE.values + [ ClaudeService::DEFAULT_ROUTE ] - generation).each do |route|
        expect(ClaudeService::THINKING_OFF).to have_key(route[:model])
      end
    end

    # Haiku 4.5 rejects the effort parameter with a 400.
    it "never pairs an effort with a model that rejects one" do
      ClaudeService::MODEL_FOR_PURPOSE.each_value do |route|
        expect(route[:model]).not_to start_with("claude-haiku") if route[:effort]
      end
    end
  end

  describe OpenaiService do
    it "sends generation to 6.1 Sol at high effort" do
      body = posted_body(OpenaiService, purpose: "generate_exercise")

      expect(body["model"]).to eq("gpt-6.1-sol")
      expect(body["reasoning"]).to eq("effort" => "high")
    end

    it "sends the default route to 6 Sol with reasoning off, capped or not" do
      [ {}, { max_tokens: 250 } ].each do |cap|
        body = posted_body(OpenaiService, purpose: "review_response", **cap)

        expect(body["model"]).to eq("gpt-6-sol")
        expect(body["reasoning"]).to eq("effort" => "none")
      end
    end

    it "sends the section judge to Astra at low effort, with its cap raised by the reasoning allowance" do
      body = posted_body(OpenaiService, purpose: "judge_section", max_tokens: CallProfiles::JUDGE_MAX_TOKENS)

      expect(body["model"]).to eq("gpt-6-astra")
      expect(body["reasoning"]).to eq("effort" => "low")
      expect(body["max_output_tokens"]).to eq(CallProfiles::JUDGE_MAX_TOKENS + 25_000)
    end

    it "lets every capped purpose either turn reasoning off or reason within an allowance" do
      generation = OpenaiService::MODEL_FOR_PURPOSE.values_at("generate_exercise", "retry_section")
      (OpenaiService::MODEL_FOR_PURPOSE.values + [ OpenaiService::DEFAULT_ROUTE ] - generation).each do |route|
        expect(OpenaiService::REASONING_OFF.key?(route[:model]) || route.key?(:reasoning_allowance)).to be(true), route.inspect
      end
    end
  end
end
