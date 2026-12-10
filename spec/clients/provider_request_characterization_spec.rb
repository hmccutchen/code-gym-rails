require "rails_helper"

# Rebaseline with UPDATE_REQUEST_SNAPSHOTS=1 only when a request-shape change is the intended deliverable.
RSpec.describe "provider request characterization" do
  REQUEST_SNAPSHOT_DIR = Rails.root.join("spec/fixtures/request_snapshots").freeze
  REQUEST_SNAPSHOT_PROVIDERS = [ ClaudeService, GeminiService, OpenaiService ].freeze
  REQUEST_SNAPSHOT_HISTORY = [ { role: "user", content: "FIRST" }, { role: "assistant", content: "REPLY" } ].freeze

  # Named for the purpose behind each shape, so a failure maps back to a caller.
  KEYWORD_SHAPES = {
    "plain"                 => {},
    "cache_system"          => { cache_system: true },
    "long_read_timeout"     => { read_timeout: CallProfiles::GENERATION_READ_TIMEOUT },
    "capped_max_tokens"     => { max_tokens: 250 },
    "routed_generation"     => { purpose: "generate_exercise", read_timeout: CallProfiles::GENERATION_READ_TIMEOUT }
  }.freeze

  # Each purpose's per-call values; its settings come from CallProfiles::BY_PURPOSE, so a snapshot proves the profile matches its call site.
  PURPOSE_SHAPES = {
    "generate_exercise"           => {},
    "retry_section"               => {},
    "review_response"             => {},
    "assess_difficulty"           => {},
    "generate_concept_reference"  => {},
    "generate_concept_ladder"     => {},
    "generate_recognition_guide"  => {},
    "explain_concept_differently" => {},
    "explain_differently"         => {},
    "review_follow_up"            => { history: REQUEST_SNAPSHOT_HISTORY },
    "duck_thread"                 => { history: REQUEST_SNAPSHOT_HISTORY },
    "pseudocode_critique"         => {},
    "pseudocode_translate"        => {},
    "judge_section"               => { response_schema: JudgeVerdict.schema_for(ExerciseSection::CodeReview) },
    "judge_review"                => { response_schema: ReviewProseVerdict.schema },
    "extract_learner_items"       => {},
    "explanation_reply"           => {},
    "generate_recall_question"    => {},
    "judge_recall_question"       => { response_schema: RecallJudgment.schema }
  }.freeze

  REQUEST_SNAPSHOT_SHAPES = (KEYWORD_SHAPES.keys + PURPOSE_SHAPES.keys.map { |shape| "purpose__#{shape}" }).freeze

  def snapshot_request(shape)
    per_call = { system: "SYSTEM TEXT", prompt: "PROMPT TEXT" }
    return AiService::Request.build(**per_call, **KEYWORD_SHAPES.fetch(shape)) unless shape.start_with?("purpose__")

    purpose_shape = shape.delete_prefix("purpose__")
    AiService.request_for(purpose_shape, **per_call, **PURPOSE_SHAPES.fetch(purpose_shape))
  end

  # Captures the posted body without a network call. Returns [service, bodies].
  def recording(service_class)
    bodies = []
    service = service_class.new("test-key")
    conn = Faraday.new do |f|
      f.adapter :test do |stub|
        stub.post(service_class::API_URL) do |env|
          bodies << env.body
          [ 200, {}, provider_success_body(service_class) ]
        end
      end
    end
    service.instance_variable_set(:@conn, conn)
    [ service, bodies ]
  end

  def snapshot_path(provider, shape)
    REQUEST_SNAPSHOT_DIR.join("#{provider}__#{shape}.json")
  end

  REQUEST_SNAPSHOT_PROVIDERS.each do |service_class|
    provider = service_class.name.sub("Service", "").downcase

    it "keeps the #{provider} duck wire shape when conceptual examples are enabled" do
      service, bodies = recording(service_class)
      user = User.create!(email: "duck-wire@example.com")
      exercise = DailyExercise.new(problem_set: {
        "pattern" => { "question" => "The sample checks a second condition only if the first passes.",
                       "answer_key" => "HIDDEN ANSWER SENTINEL" }
      })
      turn = { section: "pattern", message: "Can you give an example of short-circuiting?",
               thread: [
                 { role: "user", content: "You: I already explained a different concept." },
                 { role: "assistant", content: "Skipping the second check is called short-circuiting." }
               ] }

      service.duck_response(user, exercise, **turn)
      service.duck_response(user, exercise, **turn, concept_examples: true)

      expect(bodies.size).to eq(2)
      baseline, enabled = bodies.map { |body| JSON.parse(body) }
      system = case service_class.provider_key
      when "anthropic" then baseline.fetch("system").first
      else baseline
      end
      field = { "anthropic" => "text", "gemini" => "system_instruction", "openai" => "instructions" }.fetch(service_class.provider_key)
      system[field] = system.fetch(field).sub(DuckPrompt::KINDS, "#{DuckPrompt::KINDS}\n\n#{DuckPrompt::CONCEPT_EXAMPLES}")

      expect(enabled).to eq(baseline)
      expect(bodies.last).not_to include("HIDDEN ANSWER SENTINEL")
    end

    REQUEST_SNAPSHOT_SHAPES.each do |shape|
      context "#{provider} / #{shape}" do
        let(:body) do
          service, bodies = recording(service_class)
          service.send(:call, snapshot_request(shape))
          raise "expected exactly one request, got #{bodies.size}" unless bodies.size == 1

          # Pretty-printed so a diff reads line by line while still failing on key order.
          JSON.pretty_generate(JSON.parse(bodies.first))
        end

        let(:path) { snapshot_path(provider, shape) }

        it "matches its recorded snapshot byte for byte" do
          if ENV["UPDATE_REQUEST_SNAPSHOTS"]
            FileUtils.mkdir_p(REQUEST_SNAPSHOT_DIR)
            File.write(path, body)
          end

          expect(path).to exist,
            "No snapshot at #{path.relative_path_from(Rails.root)}. " \
            "Record it against unmodified code with UPDATE_REQUEST_SNAPSHOTS=1."

          expect(body).to eq(File.read(path))
        end
      end
    end
  end

  it "has a purpose shape for every ApiUsage purpose and for nothing else" do
    expect(PURPOSE_SHAPES.keys.sort).to eq(ApiUsage::PURPOSES.sort)
  end

  it "has no snapshot left behind for a shape that no longer exists" do
    expected = REQUEST_SNAPSHOT_PROVIDERS.flat_map { |service_class|
      provider = service_class.name.sub("Service", "").downcase
      REQUEST_SNAPSHOT_SHAPES.map { |shape| snapshot_path(provider, shape).basename.to_s }
    }

    expect(Dir.children(REQUEST_SNAPSHOT_DIR).sort).to eq(expected.sort)
  end
end
