require "rails_helper"

RSpec.describe OpenaiService do
  include AuthHelpers

  let(:service) { described_class.new("sk-proj-TestKey") }

  # Real retry configuration on a Faraday test adapter; `responses` is a queue of [status, body] pairs.
  def stubbed_connection(responses)
    Faraday.new do |f|
      f.request :retry, OpenaiService::RETRY_OPTIONS
      f.adapter :test do |stub|
        stub.post(OpenaiService::API_URL) do
          status, body = responses.shift
          [ status, {}, body ]
        end
      end
    end
  end

  def recording_connection(bodies, reply)
    Faraday.new do |f|
      f.adapter :test do |stub|
        stub.post(OpenaiService::API_URL) do |env|
          bodies << JSON.parse(env.body)
          [ 200, {}, reply.to_json ]
        end
      end
    end
  end

  def reply(output:, status: "completed", usage: { "input_tokens" => 1, "output_tokens" => 1 }, **extra)
    { "status" => status, "output" => output, "usage" => usage }.merge(extra)
  end

  def message(*content)
    { "type" => "message", "role" => "assistant", "content" => content }
  end

  def call_with(response_body, **kwargs)
    bodies = []
    service.instance_variable_set(:@conn, recording_connection(bodies, response_body))
    result = call_provider(service, system: "sys", prompt: "prompt text", **kwargs)
    [ bodies.sole, result ]
  end

  let(:hello) { reply(output: [ message({ "type" => "output_text", "text" => "hello" }) ]) }

  describe "shared response handling" do
    let(:user) { create_user_with_key }

    def logged_call(body, **options)
      service.instance_variable_set(:@conn, recording_connection([], body))
      service.send(:call_and_log, user, AiService::Request.build(purpose: "duck_thread", system: "sys", prompt: "p", **options))
    end

    %w[failed cancelled queued in_progress unknown].push(nil).each do |status|
      it "rejects status #{status.inspect} after recording billed usage, even when partial prose is allowed" do
        body = reply(status: status, output: [ message({ "type" => "output_text", "text" => "Unfinished prose" }) ],
                     error: { "message" => "private provider detail" })

        expect {
          expect { logged_call(body, allow_truncated: true) }
            .to raise_error(ProviderError, "OpenAI did not complete its response. Try again.")
        }.to change { ApiUsage.count }.by(1)
        expect(ApiUsage.last).to have_attributes(tokens_in: 1, tokens_out: 1)
      end
    end

    it "records all billed token categories on the user's local date" do
      body = hello.merge("usage" => { "input_tokens" => 10_000, "output_tokens" => 900,
                                    "input_tokens_details" => { "cached_tokens" => 4_000, "cache_write_tokens" => 5_000 } })

      Time.use_zone("Pacific/Honolulu") do
        logged_call(body)
        expect(ApiUsage.last).to have_attributes(tokens_in: 1_000, tokens_out: 900,
                                                cache_read_tokens: 4_000, cache_write_tokens: 5_000,
                                                model: OpenaiService::DEFAULT_ROUTE[:model], date: Date.current)
      end
    end

    it "records usage before refusing filtered output, even when partial prose is allowed" do
      body = reply(status: "incomplete", output: [], incomplete_details: { "reason" => "content_filter" })

      expect {
        expect { logged_call(body, allow_truncated: true) }.to raise_error(ProviderError::RefusalError)
      }.to change { ApiUsage.count }.by(1)
    end

    it "records usage before rejecting an uncapped incomplete reply" do
      body = hello.merge("status" => "incomplete")

      expect {
        expect { logged_call(body) }.to raise_error(ProviderError::TruncatedResponseError)
      }.to change { ApiUsage.count }.by(1)
    end

    it "preserves incomplete prose for callers that explicitly allow it" do
      expect(logged_call(hello.merge("status" => "incomplete"), allow_truncated: true))
        .to include(text: "hello", truncated: true)
    end
  end

  it "raises InvalidResponseError when a successful response body is not JSON" do
    service.instance_variable_set(:@conn, stubbed_connection([ [ 200, "<html>Bad gateway</html>" ] ]))

    expect { call_provider(service, system: "sys", prompt: "p") }
      .to raise_error(ProviderError::InvalidResponseError, /OpenAI returned an unreadable response/)
  end

  it "withholds a cut-off JSON body, which can carry a blind solve, from the log and still logs a non-JSON one" do
    logged = []
    allow(Rails.logger).to receive(:error) { |message| logged << message }

    expect { service.send(:unreadable_envelope!, '{"text":"{\\"better\\":\\"b\\"', "OpenAI") }
      .to raise_error(ProviderError::InvalidResponseError)
    expect { service.send(:unreadable_envelope!, "<html>Bad gateway</html>", "OpenAI") }
      .to raise_error(ProviderError::InvalidResponseError)

    expect(logged.first).to include("withheld").and(satisfy { |line| !line.include?("better") })
    expect(logged.last).to include("Bad gateway")
  end

  it "raises InvalidResponseError rather than a TypeError when a successful response body is not a JSON object" do
    service.instance_variable_set(:@conn, stubbed_connection([ [ 200, "[]" ] ]))

    expect { call_provider(service, system: "sys", prompt: "p") }
      .to raise_error(ProviderError::InvalidResponseError, /OpenAI returned an unreadable response/)
  end

  describe "#build_connection" do
    it "sends the key as a bearer token" do
      expect(service.send(:build_connection).headers["authorization"]).to eq("Bearer sk-proj-TestKey")
    end

    it "bounds the request so a hung provider cannot block a thread forever" do
      conn = service.send(:build_connection)
      expect(conn.options.open_timeout).to eq(CallProfiles::OPEN_TIMEOUT)
      expect(conn.options.timeout).to eq(CallProfiles::READ_TIMEOUT)
    end
  end

  describe "retries" do
    before { allow_any_instance_of(Faraday::Retry::Middleware).to receive(:sleep) }

    it "does not retry a generation that times out" do
      attempts = 0
      service.instance_variable_set(:@conn, Faraday.new do |f|
        f.request :retry, OpenaiService::RETRY_OPTIONS
        f.adapter(:test) { |stub| stub.post(OpenaiService::API_URL) { attempts += 1; raise Faraday::TimeoutError } }
      end)

      expect {
        call_provider(service, system: "sys", prompt: "p", read_timeout: CallProfiles::GENERATION_READ_TIMEOUT)
      }.to raise_error(ProviderError::TimeoutError, /Network error calling OpenAI/)
      expect(attempts).to eq(1)
    end

    it "does not retry a timed-out call on a route that reasons within an allowance" do
      attempts = 0
      service.instance_variable_set(:@conn, Faraday.new do |f|
        f.request :retry, OpenaiService::RETRY_OPTIONS
        f.adapter(:test) { |stub| stub.post(OpenaiService::API_URL) { attempts += 1; raise Faraday::TimeoutError } }
      end)

      expect {
        call_provider(service, system: "sys", prompt: "p", max_tokens: CallProfiles::JUDGE_MAX_TOKENS, purpose: "judge_section")
      }.to raise_error(ProviderError::TimeoutError)
      expect(attempts).to eq(1)
    end

    it "still retries a timed-out call on a route with no allowance" do
      attempts = 0
      service.instance_variable_set(:@conn, Faraday.new do |f|
        f.request :retry, OpenaiService::RETRY_OPTIONS
        f.adapter(:test) { |stub| stub.post(OpenaiService::API_URL) { attempts += 1; raise Faraday::TimeoutError } }
      end)

      expect { call_provider(service, system: "sys", prompt: "p", max_tokens: 250) }.to raise_error(ProviderError::TimeoutError)
      expect(attempts).to eq(OpenaiService::RETRY_OPTIONS[:max] + 1)
    end

    it "retries a 429 and eventually succeeds" do
      responses = [ [ 429, "" ], [ 200, hello.to_json ] ]
      service.instance_variable_set(:@conn, stubbed_connection(responses))

      expect(call_provider(service, system: "sys", prompt: "p")[:text]).to eq("hello")
      expect(responses).to be_empty
    end

    it "raises RateLimitError once retries are exhausted on a persistent 429" do
      responses = Array.new(4) { [ 429, "" ] }
      service.instance_variable_set(:@conn, stubbed_connection(responses))

      expect { call_provider(service, system: "sys", prompt: "p") }.to raise_error(ProviderError::RateLimitError)
      expect(responses.size).to eq(1)
    end

    it "raises AuthenticationError with safe guidance on a 401, without retrying" do
      responses = [ [ 401, { "error" => { "message" => "Incorrect API key provided" } }.to_json ], [ 200, hello.to_json ] ]
      service.instance_variable_set(:@conn, stubbed_connection(responses))

      expect { call_provider(service, system: "sys", prompt: "p") }
        .to raise_error(ProviderError::AuthenticationError, "OpenAI rejected your API key or its permissions. Check it in Settings.")
      expect(responses.size).to eq(1)
    end

    [ 401, 403 ].each do |status|
      it "keeps credentials out of logs and errors on HTTP #{status}" do
        body = { error: { message: "Incorrect API key provided: sk-proj-TestKey (sk-proj-Te***Key)" } }.to_json
        service.instance_variable_set(:@conn, stubbed_connection([ [ status, body ] ]))
        allow(Rails.logger).to receive(:error)

        expect { call_provider(service, system: "sys", prompt: "p") }
          .to raise_error(ProviderError::AuthenticationError, "OpenAI rejected your API key or its permissions. Check it in Settings.") { |error|
            expect(error.http_status).to eq(status)
          }
        expect(Rails.logger).not_to have_received(:error).with(/sk-proj-/)
      end
    end

    it "makes one request for a single-attempt call" do
      responses = Array.new(3) { [ 429, "" ] }
      service.instance_variable_set(:@conn, stubbed_connection(responses))

      expect { call_provider(service, system: "sys", prompt: "p", single_attempt: true) }.to raise_error(ProviderError::RateLimitError)
      expect(responses.size).to eq(2)
    end
  end

  describe "#call" do
    it "reports the exact model identifier named in the Responses API envelope" do
      model = "ft:gpt-6-sol:org:my_model:1234"
      _, result = call_with(hello.merge("model" => model))

      expect(result).to include(model: described_class::DEFAULT_ROUTE.fetch(:model), reported_model: model)
    end

    it "ignores unsafe model metadata without rejecting the reply" do
      [ nil, "", { "id" => "gpt-6-sol" }, "gpt-6-sol\nextra", "gpt-☃", "g" * 4_096, "sk-proj-TestKey" ].each do |model|
        _, result = call_with(hello.merge("model" => model))

        expect(result).to include(model: described_class::DEFAULT_ROUTE.fetch(:model), text: "hello")
        expect(result).not_to have_key(:reported_model)
      end
    end

    it "omits a reported model containing the active credential with a prefix" do
      _, result = call_with(hello.merge("model" => "ft:sk-proj-TestKey"))

      expect(result).to include(model: described_class::DEFAULT_ROUTE.fetch(:model), text: "hello")
      expect(result).not_to have_key(:reported_model)
    end

    it "posts a Responses API body at the default route's effort and reads the message text" do
      body, result = call_with(hello)

      expect(body).to eq(
        "model" => OpenaiService::DEFAULT_ROUTE[:model],
        "instructions" => "sys",
        "input" => [ { "role" => "user", "content" => "prompt text" } ],
        "store" => false,
        "reasoning" => { "effort" => OpenaiService::DEFAULT_ROUTE[:effort] }
      )
      expect(result).to eq(text: "hello", input_tokens: 1, output_tokens: 1, model: OpenaiService::DEFAULT_ROUTE[:model],
                           cache_read_tokens: 0, cache_write_tokens: 0, truncated: false, refusal: nil, http_status: 200)
    end

    # OpenAI reports an empty balance as a 429, the status a rate limit uses.
    it "reads a 429 insufficient_quota as out of credit, not a rate limit" do
      allow(Rails.logger).to receive(:warn)
      body = { "error" => { "message" => "You exceeded your current quota, please check your plan and billing details.",
                            "type" => "insufficient_quota", "code" => "insufficient_quota" } }.to_json
      service.instance_variable_set(:@conn, stubbed_connection([ [ 429, body ] ]))

      expect { call_provider(service, system: "sys", prompt: "p", single_attempt: true) }
        .to raise_error(ProviderError::BillingError) { |e|
          expect(e.http_status).to eq(429)
          expect(e.message).not_to include("exceeded")
        }
    end

    it "falls back to the status when the error envelope is null" do
      allow(Rails.logger).to receive(:warn)
      service.instance_variable_set(:@conn, stubbed_connection([ [ 429, { "error" => nil }.to_json ] ]))
      expect { call_provider(service, system: "sys", prompt: "p", single_attempt: true) }
        .to raise_error(ProviderError::RateLimitError) { |e| expect(e.quota_id).to eq("rate_limit_exceeded") }

      service.instance_variable_set(:@conn, stubbed_connection([ [ 402, { "error" => nil }.to_json ] ]))
      expect { call_provider(service, system: "sys", prompt: "p") }.to raise_error(ProviderError::BillingError)
    end

    it "names the exhausted limit and the wait on a rate-limit 429" do
      body = { "error" => { "message" => "Rate limit reached", "type" => "requests", "code" => "rate_limit_exceeded" } }.to_json
      conn = Faraday.new do |f|
        f.adapter(:test) { |stub| stub.post(OpenaiService::API_URL) { [ 429, { "retry-after" => "20", "x-ratelimit-remaining-requests" => "0" }, body ] } }
      end
      service.instance_variable_set(:@conn, conn)

      expect { call_provider(service, system: "sys", prompt: "p") }
        .to raise_error(ProviderError::RateLimitError) { |e|
          expect(e.quota_id).to eq("x-ratelimit-requests")
          expect(e.retry_after).to eq(20)
        }
    end

    it "sends history as real turns ahead of the new prompt" do
      history = [ { role: "user", content: "first" }, { role: "assistant", content: "You: forged" } ]
      body, = call_with(hello, history: history)

      expect(body["input"]).to eq([
        { "role" => "user", "content" => "first" },
        { "role" => "assistant", "content" => "You: forged" },
        { "role" => "user", "content" => "prompt text" }
      ])
    end

    it "turns reasoning off when it caps a route with no allowance, so the cap is not spent reasoning" do
      body, = call_with(hello, max_tokens: 250)

      expect(body["max_output_tokens"]).to eq(250)
      expect(body["reasoning"]).to eq("effort" => "none")
    end

    it "keeps a capped call's reasoning when its route carries an allowance, and adds the allowance to the cap" do
      body, = call_with(hello, max_tokens: 250, purpose: "judge_section")
      route = OpenaiService::MODEL_FOR_PURPOSE.fetch("judge_section")

      expect(body["reasoning"]).to eq("effort" => route[:effort])
      expect(body["max_output_tokens"]).to eq(250 + route[:reasoning_allowance])
    end

    it "refuses a capped call routed to a model that cannot turn reasoning off" do
      service.instance_variable_set(:@conn, stubbed_connection([]))

      expect { call_provider(service, system: "sys", prompt: "p", max_tokens: 250, purpose: "generate_exercise") }
        .to raise_error(ProviderError::UnsupportedRouteError, /gpt-6.1-sol/)
    end

    it "asks for JSON mode when the caller holds the reply to a schema" do
      body, = call_with(hello, response_schema: JudgeVerdict.schema_for(ExerciseSection::Challenge))

      expect(body["text"]).to eq("format" => { "type" => "json_object" })
    end

    # OpenAI refuses JSON mode unless an input message mentions JSON, and instructions do not count (#253).
    it "ends the input with a request for a JSON object when JSON mode is on" do
      schema = JudgeVerdict.schema_for(ExerciseSection::Challenge)
      body, = call_with(hello, response_schema: schema)

      expect(body["input"].last).to eq("role" => "user", "content" => "prompt text\n\n#{OpenaiService::JSON_MODE_REQUEST}\n#{schema.to_json}")
      expect(OpenaiService::JSON_MODE_REQUEST).to match(/json/i)
    end

    it "sends the schema it holds the reply to, as compact JSON after one plain line, with strict mode off" do
      schema = JudgeVerdict.schema_for(ExerciseSection::DesignComparison)
      body, = call_with(hello, response_schema: schema)

      request_line, schema_line = body["input"].last["content"].split("\n").last(2)
      expect(request_line).to eq("Reply with a JSON object matching this JSON Schema:")
      expect(JSON.parse(schema_line)).to eq(schema.deep_stringify_keys)
      expect(schema_line).not_to include("\n", ": ")
      expect(body["text"]).to eq("format" => { "type" => "json_object" })
    end

    it "leaves the input as written when JSON mode is off" do
      body, = call_with(hello)

      expect(body["input"].last).to eq("role" => "user", "content" => "prompt text")
    end

    it "sends a request without a schema exactly as before the schema line existed" do
      body, = call_with(hello, max_tokens: 250)

      expect(body).to eq("model" => OpenaiService::DEFAULT_ROUTE[:model], "instructions" => "sys",
                         "input" => [ { "role" => "user", "content" => "prompt text" } ], "store" => false,
                         "reasoning" => { "effort" => "none" }, "max_output_tokens" => 250)
    end

    it "joins the message's text parts and skips reasoning items" do
      response = reply(output: [
        { "type" => "reasoning", "summary" => [] },
        message({ "type" => "output_text", "text" => "{\"a\":" }, { "type" => "output_text", "text" => "1}" })
      ])

      expect(call_with(response).last[:text]).to eq("{\"a\":1}")
    end

    # input_tokens includes the cached part, so subtracting it keeps any token from being priced twice.
    it "keeps cached tokens out of tokens_in" do
      usage = { "input_tokens" => 14_199, "input_tokens_details" => { "cached_tokens" => 8_171 },
                "output_tokens" => 900, "output_tokens_details" => { "reasoning_tokens" => 600 } }
      result = call_with(reply(output: [ message({ "type" => "output_text", "text" => "x" }) ], usage: usage)).last

      expect(result).to include(input_tokens: 6_028, cache_read_tokens: 8_171, output_tokens: 900)
    end

    it "records cache writes separately from ordinary input and cache reads" do
      usage = { "input_tokens" => 10_000,
                "input_tokens_details" => { "cached_tokens" => 4_000, "cache_write_tokens" => 5_000 },
                "output_tokens" => 900 }
      result = call_with(reply(output: [], usage: usage)).last

      expect(result).to include(input_tokens: 1_000, cache_read_tokens: 4_000,
                               cache_write_tokens: 5_000, output_tokens: 900)
    end

    it "reports an incomplete reply as truncated" do
      response = reply(status: "incomplete", incomplete_details: { "reason" => "max_output_tokens" },
                       output: [ message({ "type" => "output_text", "text" => "{\"cut" }) ])

      expect(call_with(response, max_tokens: 250).last).to include(truncated: true, refusal: nil)
    end

    it "reports a content-filtered reply as a refusal, not as truncation" do
      response = reply(status: "incomplete", incomplete_details: { "reason" => "content_filter" }, output: [])

      expect(call_with(response).last).to include(truncated: false, refusal: "content_filter")
    end

    it "reports a refusal in the message as a refusal" do
      response = reply(output: [ message({ "type" => "refusal", "refusal" => "I can't help with that." }) ])

      expect(call_with(response).last).to include(text: "", refusal: "unspecified")
    end

    it "raises ProviderError on a non-success response without leaking the raw body" do
      service.instance_variable_set(:@conn, stubbed_connection([ [ 400, "<html>secret page</html>" ] ]))

      expect { call_provider(service, system: "sys", prompt: "p") }
        .to raise_error(ProviderError, "OpenAI API error 400") { |error| expect(error.http_status).to eq(400) }
    end
  end

  describe "an error body with a field that is not an object" do
    include_examples "a provider reading an error field that is not an object"
  end

  describe "a reply with a field that is not an object" do
    let(:user) { create_user_with_key }
    let(:text_output) { [ message({ "type" => "output_text", "text" => "hello" }) ] }

    def logged_call(response)
      service.instance_variable_set(:@conn, recording_connection([], response))
      request = AiService::Request.build(purpose: "duck_thread", system: "sys", prompt: "p", single_attempt: true)
      service.send(:call_and_log, user, request)
    end

    [ "cached", [ "cached" ] ].each do |details|
      it "counts no cached tokens and records one usage row when input_tokens_details is #{details.inspect}" do
        usage = { "input_tokens" => 10, "output_tokens" => 2, "input_tokens_details" => details }

        expect { expect(logged_call(reply(output: text_output, usage: usage))).to include(text: "hello", input_tokens: 10) }
          .to change(ApiUsage, :count).by(1)
        expect(ApiUsage.last).to have_attributes(tokens_in: 10, cache_read_tokens: 0, cache_write_tokens: 0)
      end
    end

    it "counts no tokens and records one usage row when usage is a string" do
      expect { expect(logged_call(reply(output: text_output, usage: "unknown"))).to include(text: "hello") }
        .to change(ApiUsage, :count).by(1)
    end

    it "returns the reply and records one usage row when a completed reply's incomplete_details is a string" do
      response = reply(output: text_output, incomplete_details: "none")

      expect { expect(logged_call(response)).to include(text: "hello", truncated: false, refusal: nil) }
        .to change(ApiUsage, :count).by(1)
    end

    {
      "input_tokens"       => [ { "input_tokens" => :bad }, { tokens_in: 0 } ],
      "output_tokens"      => [ { "output_tokens" => :bad }, { tokens_out: 0 } ],
      "cached_tokens"      => [ { "input_tokens_details" => { "cached_tokens" => :bad, "cache_write_tokens" => 2 } },
                                { tokens_in: 8, cache_read_tokens: 0 } ],
      "cache_write_tokens" => [ { "input_tokens_details" => { "cached_tokens" => 3, "cache_write_tokens" => :bad } },
                                { tokens_in: 7, cache_write_tokens: 0 } ]
    }.each do |field, (fields, expected)|
      [ { "n" => 5 }, [ 5 ], "5", 2**40, -3 ].each do |count|
        it "counts #{field} as zero and records one usage row when it is #{count.inspect}" do
          usage = { "input_tokens" => 10, "output_tokens" => 2 }.merge(fields).to_json.gsub('"bad"', count.to_json)

          expect { expect(logged_call(reply(output: text_output, usage: JSON.parse(usage)))).to include(text: "hello") }
            .to change(ApiUsage, :count).by(1)
          expect(ApiUsage.last).to have_attributes(expected)
        end
      end
    end

    [ "hello", { "type" => "message" }, 7 ].each do |output|
      it "finds no text, records one usage row and leaves the caller an InvalidResponseError when output is #{output.inspect}" do
        result = nil
        expect { result = logged_call(reply(output: output)) }.to change(ApiUsage, :count).by(1)
        expect { service.send(:text_or_raise, result, subject: "duck response") }
          .to raise_error(ProviderError::InvalidResponseError)
      end
    end

    it "skips output items and content parts that are not objects and records one usage row" do
      output = [ 1, "message", nil, message(1, "output_text", { "type" => "output_text", "text" => "hello" }) ]

      expect { expect(logged_call(reply(output: output))).to include(text: "hello", refusal: nil) }
        .to change(ApiUsage, :count).by(1)
    end

    [ { "a" => 1 }, [ 1, 2 ], 7 ].each do |text|
      it "reads no text, records one usage row and leaves every caller an InvalidResponseError when any text part's text is #{text.inspect}" do
        allow(Rails.logger).to receive(:error)
        part = { "type" => "output_text", "text" => text }
        result = nil
        expect { result = logged_call(reply(output: [ message({ "type" => "output_text", "text" => "hello" }, part) ])) }
          .to change(ApiUsage, :count).by(1)

        expect(result).to include(text: nil)
        expect { service.send(:text_or_raise, result, subject: "duck response") }.to raise_error(ProviderError::InvalidResponseError)
        expect { service.send(:parse_json_object, result[:text], subject: "verdict") }.to raise_error(ProviderError::InvalidResponseError)
      end
    end

    it "keeps the text when a part whose type is not output_text carries a text that is not a string" do
      output = [ message({ "type" => "output_text", "text" => "hello" }, { "type" => "summary_text", "text" => 7 }) ]

      expect(logged_call(reply(output: output))).to include(text: "hello")
    end

    it "reads no text and records one usage row when a message's content is not a list" do
      output = [ { "type" => "message", "content" => { "type" => "output_text", "text" => "hello" } } ]

      expect { expect(logged_call(reply(output: output))).to include(text: "") }.to change(ApiUsage, :count).by(1)
    end

    it "raises a truncation error and records one usage row when an incomplete reply's incomplete_details is a string" do
      allow(Rails.logger).to receive(:warn)
      response = reply(status: "incomplete", output: text_output, incomplete_details: "content_filter")

      expect { expect { logged_call(response) }.to raise_error(ProviderError::TruncatedResponseError) }
        .to change(ApiUsage, :count).by(1)
    end
  end

  describe "a reply whose token counts cannot all be read" do
    let(:user) { create_user_with_key }
    let(:counts) { { "input_tokens" => 10, "output_tokens" => 2, "input_tokens_details" => { "cached_tokens" => 3, "cache_write_tokens" => 2 } } }
    let(:valid_reply) { reply(output: [ message({ "type" => "output_text", "text" => "hello" }) ], usage: counts) }

    it_behaves_like "a provider reading a reply leaf of any shape",
                    count_paths: [ [ "usage", "input_tokens" ], [ "usage", "output_tokens" ],
                                   [ "usage", "input_tokens_details", "cached_tokens" ], [ "usage", "input_tokens_details", "cache_write_tokens" ] ],
                    other_paths: [ [ "usage" ], [ "usage", "input_tokens_details" ], [ "output" ], [ "output", 0 ],
                                   [ "output", 0, "content" ], [ "output", 0, "content", 0 ], [ "output", 0, "content", 0, "text" ] ],
                    required_paths: [ [ "usage" ], [ "usage", "input_tokens" ], [ "usage", "output_tokens" ] ]

    def logged_usage(usage)
      service.instance_variable_set(:@conn, stubbed_connection([ [ 200, valid_reply.merge("usage" => usage).to_json ] ]))
      service.send(:call_and_log, user, AiService::Request.build(purpose: "duck_thread", system: "sys", prompt: "p", single_attempt: true))
    end

    before { allow(Rails.logger).to receive(:warn) }

    it "floors the input count at zero and marks the counts unknown when the cache counts add up to more than the input count" do
      result = logged_usage(counts.merge("input_tokens_details" => { "cached_tokens" => 8, "cache_write_tokens" => 5 }))

      expect(result).to include(input_tokens: 0, cache_read_tokens: 8, cache_write_tokens: 5, tokens_unknown: true)
      expect(ApiUsage.last).to have_attributes(tokens_in: 0, cache_read_tokens: 8, cache_write_tokens: 5)
      expect(Rails.logger).to have_received(:warn).with(a_string_including("[usage]", "OpenaiService", "input_tokens")).once
    end

    it "marks the counts unknown when input_tokens_details is not an object" do
      expect(logged_usage(counts.merge("input_tokens_details" => "cached"))).to include(input_tokens: 10, tokens_unknown: true)
    end

    it "keeps the counts known when input_tokens_details is absent" do
      expect(logged_usage(counts.except("input_tokens_details"))).to include(input_tokens: 10).and(satisfy { |reply| !reply.key?(:tokens_unknown) })
    end
  end
end
