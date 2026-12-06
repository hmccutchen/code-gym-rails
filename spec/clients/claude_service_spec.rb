require "rails_helper"

RSpec.describe ClaudeService do
  let(:service) { described_class.new("sk-ant-test") }

  # Real retry configuration on a Faraday test adapter; `responses` is a queue of [status, body] pairs.
  def stubbed_connection(responses)
    Faraday.new do |f|
      f.request :retry, ClaudeService::RETRY_OPTIONS
      f.adapter :test do |stub|
        stub.post(ClaudeService::API_URL) do
          status, body = responses.shift
          [ status, {}, body ]
        end
      end
    end
  end

  def success_body(text: "hello")
    { "content" => [ { "type" => "text", "text" => text } ], "usage" => { "input_tokens" => 1, "output_tokens" => 1 } }.to_json
  end

  it "raises InvalidResponseError rather than a bare JSON::ParserError when a successful response body is not JSON" do
    service.instance_variable_set(:@conn, stubbed_connection([ [ 200, "<html>Bad gateway</html>" ] ]))

    expect { call_provider(service, system: "sys", prompt: "p") }
      .to raise_error(ProviderError::InvalidResponseError, /Claude returned an unreadable response/)
  end

  it "withholds a cut-off JSON body, which can carry a blind solve, from the log and still logs a non-JSON one" do
    logged = []
    allow(Rails.logger).to receive(:error) { |message| logged << message }

    expect { service.send(:unreadable_envelope!, '{"text":"{\\"better\\":\\"b\\"', "Claude") }
      .to raise_error(ProviderError::InvalidResponseError)
    expect { service.send(:unreadable_envelope!, '"{\\"better\\":\\"b\\"', "Claude") }
      .to raise_error(ProviderError::InvalidResponseError)
    expect { service.send(:unreadable_envelope!, "<html>Bad gateway</html>", "Claude") }
      .to raise_error(ProviderError::InvalidResponseError)

    expect(logged.first(2)).to all(include("withheld").and(satisfy { |line| !line.include?("better") }))
    expect(logged.last).to include("Bad gateway")
  end

  it "raises InvalidResponseError rather than a TypeError when a successful response body is not a JSON object" do
    service.instance_variable_set(:@conn, stubbed_connection([ [ 200, "[]" ] ]))

    expect { call_provider(service, system: "sys", prompt: "p") }
      .to raise_error(ProviderError::InvalidResponseError, /Claude returned an unreadable response/)
  end

  describe "#build_connection" do
    it "sets Anthropic auth headers" do
      conn = service.send(:build_connection)
      expect(conn.headers["x-api-key"]).to eq("sk-ant-test")
      expect(conn.headers["anthropic-version"]).to eq("2023-06-01")
    end

    it "bounds the request so a hung provider cannot block a thread forever" do
      conn = service.send(:build_connection)
      expect(conn.options.open_timeout).to eq(CallProfiles::OPEN_TIMEOUT)
      expect(conn.options.timeout).to eq(CallProfiles::READ_TIMEOUT)
    end
  end

  describe "per-call read budget" do
    def recording_connection(attempts, raise_timeout: true)
      Faraday.new do |f|
        f.request :retry, ClaudeService::RETRY_OPTIONS.merge(interval: 0, max_interval: 0)
        f.adapter :test do |stub|
          stub.post(ClaudeService::API_URL) do |env|
            attempts << env.request.timeout
            raise Faraday::TimeoutError, "Net::ReadTimeout" if raise_timeout

            [ 200, {}, success_body ]
          end
        end
      end
    end

    it "applies the caller's read timeout to the request itself" do
      attempts = []
      service.instance_variable_set(:@conn, recording_connection(attempts, raise_timeout: false))

      call_provider(service, system: "sys", prompt: "p", read_timeout: CallProfiles::GENERATION_READ_TIMEOUT)

      expect(attempts).to eq([ CallProfiles::GENERATION_READ_TIMEOUT ])
    end

    it "does not retry a generation that times out, since it was very likely finished and billed" do
      attempts = []
      service.instance_variable_set(:@conn, recording_connection(attempts))

      expect {
        call_provider(service, system: "sys", prompt: "p", read_timeout: CallProfiles::GENERATION_READ_TIMEOUT)
      }.to raise_error(ProviderError::TimeoutError, /Network error calling Claude/)

      expect(attempts.size).to eq(1)
    end

    it "does not retry a grading call that times out, since it was usually billed and runs past READ_TIMEOUT" do
      attempts = []
      service.instance_variable_set(:@conn, recording_connection(attempts))

      expect {
        call_provider(service, system: "sys", prompt: "p", read_timeout: CallProfiles::REVIEW_READ_TIMEOUT)
      }.to raise_error(ProviderError::TimeoutError, /Network error calling Claude/)

      expect(attempts).to eq([ CallProfiles::REVIEW_READ_TIMEOUT ])
    end

    it "still retries a short call that times out" do
      attempts = []
      service.instance_variable_set(:@conn, recording_connection(attempts))

      expect {
        call_provider(service, system: "sys", prompt: "p")
      }.to raise_error(ProviderError::TimeoutError, /Network error calling Claude/)

      expect(attempts.size).to eq(ClaudeService::RETRY_OPTIONS[:max] + 1)
    end
  end

  describe "retry/backoff" do
    # The backoff sleeps for real; these assert attempt counts and errors, never timing.
    before { allow_any_instance_of(Faraday::Retry::Middleware).to receive(:sleep) }

    it "raises a timeout-specific error when the provider never responds" do
      conn = Faraday.new do |f|
        f.request :retry, ClaudeService::RETRY_OPTIONS.merge(max: 0)
        f.adapter :test do |stub|
          stub.post(ClaudeService::API_URL) { raise Faraday::TimeoutError }
        end
      end
      service.instance_variable_set(:@conn, conn)

      expect {
        call_provider(service, system: "sys", prompt: "prompt")
      }.to raise_error(ProviderError::TimeoutError, /Network error calling Claude/)
    end

    it "raises a plain error for a non-timeout network failure" do
      conn = Faraday.new do |f|
        f.adapter :test do |stub|
          stub.post(ClaudeService::API_URL) { raise Faraday::ConnectionFailed, "no route" }
        end
      end
      service.instance_variable_set(:@conn, conn)

      error = nil
      begin
        call_provider(service, system: "sys", prompt: "prompt")
      rescue ProviderError => e
        error = e
      end

      expect(error).to be_a(ProviderError)
      expect(error).not_to be_a(ProviderError::TimeoutError)
      expect(error.message).to match(/Network error calling Claude/)
    end

    it "retries a 429 and eventually succeeds" do
      responses = [ [ 429, "" ], [ 200, success_body ] ]
      service.instance_variable_set(:@conn, stubbed_connection(responses))

      result = call_provider(service, system: "sys", prompt: "prompt")

      expect(result[:text]).to eq("hello")
      expect(responses).to be_empty
    end

    it "raises RateLimitError once retries are exhausted on a persistent 429" do
      responses = [ [ 429, "" ], [ 429, "" ], [ 429, "" ], [ 429, "" ] ]
      service.instance_variable_set(:@conn, stubbed_connection(responses))

      expect {
        call_provider(service, system: "sys", prompt: "prompt")
      }.to raise_error(ProviderError::RateLimitError)
      # 3 total attempts (max: 2 retries) — one response left unused.
      expect(responses.size).to eq(1)
    end

    it "raises RateLimitError (not a generic Error) once retries are exhausted on a persistent 529" do
      responses = [ [ 529, "" ], [ 529, "" ], [ 529, "" ], [ 529, "" ] ]
      service.instance_variable_set(:@conn, stubbed_connection(responses))

      expect {
        call_provider(service, system: "sys", prompt: "prompt")
      }.to raise_error(ProviderError::RateLimitError)
      expect(responses.size).to eq(1)
    end

    it "raises AuthenticationError immediately on a 401, without retrying" do
      responses = [ [ 401, { "error" => { "message" => "invalid x-api-key" } }.to_json ], [ 200, success_body ] ]
      service.instance_variable_set(:@conn, stubbed_connection(responses))

      expect {
        call_provider(service, system: "sys", prompt: "prompt")
      }.to raise_error(ProviderError::AuthenticationError, "Anthropic rejected your API key or its permissions. Check it in Settings.")
      # 401 is not in retry_statuses, so the second stubbed response is never consumed.
      expect(responses.size).to eq(1)
    end

    [ 401, 403 ].each do |status|
      it "keeps credentials out of logs and errors on HTTP #{status}" do
        body = { error: { message: "API key sk-ant-TestKeyFragment is not valid" } }.to_json
        service.instance_variable_set(:@conn, stubbed_connection([ [ status, body ] ]))
        allow(Rails.logger).to receive(:error)

        expect { call_provider(service, system: "sys", prompt: "prompt") }
          .to raise_error(ProviderError::AuthenticationError, /\AAnthropic rejected your API key/) { |error|
            expect(error.http_status).to eq(status)
            expect(error.message).not_to include("sk-ant-")
          }
        expect(Rails.logger).not_to have_received(:error).with(/sk-ant-/)
      end
    end

    describe "a single-attempt call" do
      it "makes one request for a 429 and raises" do
        responses = [ [ 429, "" ], [ 429, "" ], [ 429, "" ] ]
        service.instance_variable_set(:@conn, stubbed_connection(responses))

        expect { call_provider(service, system: "sys", prompt: "p", single_attempt: true) }.to raise_error(ProviderError::RateLimitError)
        expect(responses.size).to eq(2)
      end

      it "makes one request for a timeout and raises" do
        attempts = 0
        conn = Faraday.new do |f|
          f.request :retry, ClaudeService::RETRY_OPTIONS
          f.adapter(:test) { |stub| stub.post(ClaudeService::API_URL) { attempts += 1; raise Faraday::TimeoutError } }
        end
        service.instance_variable_set(:@conn, conn)

        expect { call_provider(service, system: "sys", prompt: "p", single_attempt: true) }.to raise_error(ProviderError::TimeoutError)
        expect(attempts).to eq(1)
      end

      it "leaves an unflagged call on every retry attempt" do
        attempts = 0
        conn = Faraday.new do |f|
          f.request :retry, ClaudeService::RETRY_OPTIONS
          f.adapter(:test) { |stub| stub.post(ClaudeService::API_URL) { attempts += 1; raise Faraday::TimeoutError } }
        end
        service.instance_variable_set(:@conn, conn)

        expect { call_provider(service, system: "sys", prompt: "p") }.to raise_error(ProviderError::TimeoutError)
        expect(attempts).to eq(CallProfiles::RETRY_MAX + 1)
      end
    end
  end

  describe "#call" do
    it "reports the model named in the Anthropic response separately from the requested route" do
      model = "claude-sonnet-5-5-20261006"
      response = JSON.parse(success_body).merge("model" => model)
      service.instance_variable_set(:@conn, stubbed_connection([ [ 200, response.to_json ] ]))

      result = call_provider(service, system: "sys", prompt: "p")

      expect(result).to include(model: described_class::DEFAULT_ROUTE.fetch(:model), reported_model: model)
    end

    it "posts the Anthropic-shaped request body and normalizes the response" do
      fake_response = instance_double(Faraday::Response, success?: true, status: 200,
        body: {
          "content" => [ { "type" => "text", "text" => "hello" } ],
          "usage"   => { "input_tokens" => 10, "output_tokens" => 20 }
        }.to_json)
      fake_conn = instance_double(Faraday::Connection)
      service.instance_variable_set(:@conn, fake_conn)

      expect(fake_conn).to receive(:post) do |url, body|
        expect(url).to eq(ClaudeService::API_URL)
        parsed = JSON.parse(body)
        expect(parsed["model"]).to eq(ClaudeService::DEFAULT_ROUTE[:model])
        expect(parsed["system"]).to eq("sys")
        expect(parsed["messages"]).to eq([ { "role" => "user", "content" => "prompt text" } ])
        fake_response
      end

      result = call_provider(service, system: "sys", prompt: "prompt text")
      expect(result).to eq(text: "hello", input_tokens: 10, output_tokens: 20, truncated: false, refusal: nil,
                           model: ClaudeService::DEFAULT_ROUTE[:model], cache_read_tokens: 0, cache_write_tokens: 0,
                           http_status: 200)
    end

    it "reports cache reads and writes separately from input tokens, since each is billed at its own rate" do
      fake_response = instance_double(Faraday::Response, success?: true, status: 200,
        body: {
          "content" => [ { "type" => "text", "text" => "hello" } ],
          "usage"   => { "input_tokens" => 10, "output_tokens" => 20,
                         "cache_read_input_tokens" => 900, "cache_creation_input_tokens" => 1_100 }
        }.to_json)
      service.instance_variable_set(:@conn, instance_double(Faraday::Connection, post: fake_response))

      result = call_provider(service, system: "sys", prompt: "p")

      expect(result).to include(input_tokens: 10, cache_read_tokens: 900, cache_write_tokens: 1_100)
    end

    it "finds the text block even when a thinking block precedes it" do
      body = {
        "content" => [
          { "type" => "thinking", "thinking" => "reasoning about the answer" },
          { "type" => "text", "text" => "hello" }
        ],
        "usage" => { "input_tokens" => 10, "output_tokens" => 20 }
      }.to_json
      fake_response = instance_double(Faraday::Response, success?: true, status: 200, body: body)
      service.instance_variable_set(:@conn, instance_double(Faraday::Connection, post: fake_response))

      expect(call_provider(service, system: "sys", prompt: "prompt text")[:text]).to eq("hello")
    end

    it "sends MAX_TOKENS as the request's output budget" do
      fake_response = instance_double(Faraday::Response, success?: true, status: 200, body: success_body)
      fake_conn = instance_double(Faraday::Connection)
      service.instance_variable_set(:@conn, fake_conn)

      expect(fake_conn).to receive(:post) do |_url, body|
        expect(JSON.parse(body)["max_tokens"]).to eq(ClaudeService::MAX_TOKENS)
        fake_response
      end

      call_provider(service, system: "sys", prompt: "prompt text")
    end

    it "keeps an output budget large enough for a full three-section review, which overran the old 2,500 tokens" do
      expect(ClaudeService::MAX_TOKENS).to be >= 8_000
    end

    it "does not send a thinking override when max_tokens is not overridden" do
      fake_response = instance_double(Faraday::Response, success?: true, status: 200, body: success_body)
      fake_conn = instance_double(Faraday::Connection)
      service.instance_variable_set(:@conn, fake_conn)

      expect(fake_conn).to receive(:post) do |_url, body|
        expect(JSON.parse(body)).not_to have_key("thinking")
        fake_response
      end

      call_provider(service, system: "sys", prompt: "prompt text")
    end

    describe "thinking-off for a capped call" do
      def capped_body(model)
        body = nil
        fake_conn = instance_double(Faraday::Connection)
        service.instance_variable_set(:@conn, fake_conn)
        allow(service).to receive(:route_for).and_return({ model: model })
        allow(fake_conn).to receive(:post) do |_url, raw|
          body = JSON.parse(raw)
          instance_double(Faraday::Response, success?: true, status: 200, body: success_body)
        end
        call_provider(service, system: "sys", prompt: "p", max_tokens: 100)
        body
      end

      it "sends between_tools on Sonnet 5.5" do
        expect(capped_body("claude-sonnet-5-5")["thinking"]).to eq("type" => "between_tools")
      end

      it "sends disabled on Haiku 4.5" do
        expect(capped_body("claude-haiku-4-5")["thinking"]).to eq("type" => "disabled")
      end

      it "refuses a capped call on a model with no thinking-off setting, before sending, as an AiService error" do
        posts = 0
        conn = Faraday.new { |f| f.adapter(:test) { |stub| stub.post(ClaudeService::API_URL) { posts += 1; [ 200, {}, success_body ] } } }
        service.instance_variable_set(:@conn, conn)
        allow(service).to receive(:route_for).and_return({ model: "claude-opus-5-5" })

        expect { call_provider(service, system: "sys", prompt: "p", max_tokens: 100) }
          .to raise_error(ProviderError::UnsupportedRouteError, /claude-opus-5-5/)
        expect(posts).to eq(0)
        expect(ProviderError::UnsupportedRouteError).to be < ProviderError
      end
    end

    it "reports truncation when the model stopped at the output cap" do
      body = {
        "content"     => [ { "type" => "text", "text" => '{"code_review": {"correct": ["half a sen' } ],
        "stop_reason" => "max_tokens",
        "usage"       => { "input_tokens" => 10, "output_tokens" => 2500 }
      }.to_json
      fake_response = instance_double(Faraday::Response, success?: true, status: 200, body: body)
      service.instance_variable_set(:@conn, instance_double(Faraday::Connection, post: fake_response))

      expect(call_provider(service, system: "sys", prompt: "prompt text")[:truncated]).to be(true)
    end

    it "reports a refusal and its category as data, with the billed usage, rather than as an empty-response error" do
      body = {
        "content"      => [],
        "stop_reason"  => "refusal",
        "stop_details" => { "type" => "refusal", "category" => "cyber", "explanation" => "declined" },
        "usage"        => { "input_tokens" => 10, "output_tokens" => 0 }
      }.to_json
      fake_response = instance_double(Faraday::Response, success?: true, status: 200, body: body)
      service.instance_variable_set(:@conn, instance_double(Faraday::Connection, post: fake_response))

      result = call_provider(service, system: "sys", prompt: "prompt text")

      expect(result[:refusal]).to eq("cyber")
      expect(result[:input_tokens]).to eq(10)
    end

    it "does not report truncation for a normal end_turn stop reason" do
      body = {
        "content"     => [ { "type" => "text", "text" => "hello" } ],
        "stop_reason" => "end_turn",
        "usage"       => { "input_tokens" => 10, "output_tokens" => 20 }
      }.to_json
      fake_response = instance_double(Faraday::Response, success?: true, status: 200, body: body)
      service.instance_variable_set(:@conn, instance_double(Faraday::Connection, post: fake_response))

      result = call_provider(service, system: "sys", prompt: "prompt text")
      expect(result[:text]).to eq("hello")
      expect(result[:truncated]).to be(false)
    end

    it "raises ProviderError on a non-success response" do
      fake_response = instance_double(Faraday::Response, success?: false, status: 500, body: "boom")
      fake_conn = instance_double(Faraday::Connection, post: fake_response)
      service.instance_variable_set(:@conn, fake_conn)

      expect {
        call_provider(service, system: "sys", prompt: "prompt")
      }.to raise_error(ProviderError, /Claude API error 500/) { |error| expect(error.http_status).to eq(500) }
    end

    it "surfaces the provider's own error message when the body includes one" do
      body = { "type" => "error", "error" => { "type" => "invalid_request_error", "message" => "messages: at least one message is required" } }.to_json
      fake_response = instance_double(Faraday::Response, success?: false, status: 400, body: body)
      fake_conn = instance_double(Faraday::Connection, post: fake_response)
      service.instance_variable_set(:@conn, fake_conn)

      expect {
        call_provider(service, system: "sys", prompt: "prompt")
      }.to raise_error(ProviderError, "messages: at least one message is required")
    end

    # Per platform.claude.com's errors and rate-limits pages, none of these is a rate limit.
    {
      "a credit-balance 400"   => [ 400, { "type" => "invalid_request_error", "message" => "Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits." } ],
      "a spend-limit 400"      => [ 400, { "type" => "invalid_request_error", "message" => "You have reached your specified API usage limits. You will regain access on 2026-11-01 at 00:00 UTC." } ],
      "a 402 billing_error"    => [ 402, { "type" => "billing_error", "message" => "There is an issue with your billing." } ],
      "a tier spend-cap 429"   => [ 429, { "type" => "rate_limit_error", "message" => "You have reached your API usage limits.", "details" => { "error_code" => "enforced_spend_limit_reached" } } ]
    }.each do |label, (status, error)|
      it "reads #{label} as out of credit, not a rate limit" do
        allow(Rails.logger).to receive(:warn)
        service.instance_variable_set(:@conn, stubbed_connection([ [ status, { "type" => "error", "error" => error }.to_json ] ]))

        expect { call_provider(service, system: "sys", prompt: "prompt", single_attempt: true) }
          .to raise_error(ProviderError::BillingError) { |e|
            expect(e.http_status).to eq(status)
            expect(e.message).not_to include("credit balance", "regain access")
          }
      end
    end

    it "names the exhausted limit family and the wait on a 429" do
      headers = { "retry-after" => "17", "anthropic-ratelimit-requests-remaining" => "40",
                  "anthropic-ratelimit-input-tokens-remaining" => "0" }
      conn = Faraday.new do |f|
        f.adapter(:test) { |stub| stub.post(ClaudeService::API_URL) { [ 429, headers, { "type" => "error", "error" => { "type" => "rate_limit_error", "message" => "x" } }.to_json ] } }
      end
      service.instance_variable_set(:@conn, conn)

      expect { call_provider(service, system: "sys", prompt: "prompt") }
        .to raise_error(ProviderError::RateLimitError) { |e|
          expect(e.quota_id).to eq("anthropic-ratelimit-input-tokens")
          expect(e.retry_after).to eq(17)
        }
    end

    it "falls back to the status when the error envelope is null" do
      allow(Rails.logger).to receive(:warn)
      service.instance_variable_set(:@conn, stubbed_connection([ [ 429, { "type" => "error", "error" => nil }.to_json ] ]))
      expect { call_provider(service, system: "sys", prompt: "prompt", single_attempt: true) }
        .to raise_error(ProviderError::RateLimitError) { |e| expect(e.quota_id).to eq("rate_limit_error") }

      service.instance_variable_set(:@conn, stubbed_connection([ [ 400, { "type" => "error", "error" => nil }.to_json ] ]))
      expect { call_provider(service, system: "sys", prompt: "prompt") }
        .to raise_error(ProviderError) { |e| expect(e).not_to be_a(ProviderError::BillingError) }
    end

    it "falls back to the error type as the quota id when no family reads zero" do
      conn = Faraday.new do |f|
        f.adapter(:test) { |stub| stub.post(ClaudeService::API_URL) { [ 529, {}, { "type" => "error", "error" => { "type" => "overloaded_error", "message" => "x" } }.to_json ] } }
      end
      service.instance_variable_set(:@conn, conn)

      expect { call_provider(service, system: "sys", prompt: "prompt") }
        .to raise_error(ProviderError::RateLimitError) { |e| expect(e.quota_id).to eq("overloaded_error") }
    end

    it "does not leak the raw response body into the exception message" do
      huge_body = "error detail " * 100
      fake_response = instance_double(Faraday::Response, success?: false, status: 500, body: huge_body)
      fake_conn = instance_double(Faraday::Connection, post: fake_response)
      service.instance_variable_set(:@conn, fake_conn)

      expect {
        call_provider(service, system: "sys", prompt: "prompt")
      }.to raise_error(ProviderError) { |e| expect(e.message).not_to include(huge_body) }
    end

    it "logs a truncated snippet of the raw response body server-side" do
      huge_body = "y" * 1000
      fake_response = instance_double(Faraday::Response, success?: false, status: 500, body: huge_body)
      fake_conn = instance_double(Faraday::Connection, post: fake_response)
      service.instance_variable_set(:@conn, fake_conn)

      expect(Rails.logger).to receive(:error) do |msg|
        expect(msg).to include("Claude API error 500 body")
        expect(msg).to include("truncated, #{huge_body.bytesize} bytes total")
      end

      expect { call_provider(service, system: "sys", prompt: "prompt") }.to raise_error(ProviderError)
    end

    it "wraps system in a cache_control content block when cache_system is true" do
      captured_body = nil
      conn = instance_double(Faraday::Connection)
      allow(conn).to receive(:post) do |_url, body|
        captured_body = JSON.parse(body)
        instance_double(Faraday::Response, success?: true, status: 200, body: {
          "content" => [ { "type" => "text", "text" => "hello" } ],
          "usage"   => { "input_tokens" => 1, "output_tokens" => 1 }
        }.to_json)
      end
      service.instance_variable_set(:@conn, conn)

      call_provider(service, system: "shared context", prompt: "prompt text", cache_system: true)

      expect(captured_body["system"]).to eq(
        [ { "type" => "text", "text" => "shared context", "cache_control" => { "type" => "ephemeral" } } ]
      )
    end

    it "sends system as a plain string when cache_system is false (default)" do
      captured_body = nil
      conn = instance_double(Faraday::Connection)
      allow(conn).to receive(:post) do |_url, body|
        captured_body = JSON.parse(body)
        instance_double(Faraday::Response, success?: true, status: 200, body: {
          "content" => [ { "type" => "text", "text" => "hello" } ],
          "usage"   => { "input_tokens" => 1, "output_tokens" => 1 }
        }.to_json)
      end
      service.instance_variable_set(:@conn, conn)

      call_provider(service, system: "sys", prompt: "prompt text")

      expect(captured_body["system"]).to eq("sys")
    end
  end

  describe "#call with history" do
    def captured_body(**kwargs)
      body = nil
      conn = Faraday.new do |f|
        f.adapter :test do |stub|
          stub.post(ClaudeService::API_URL) do |env|
            body = JSON.parse(env.body)
            [ 200, {}, success_body ]
          end
        end
      end
      service.instance_variable_set(:@conn, conn)
      call_provider(service, system: "sys", prompt: "new turn", **kwargs)
      body
    end

    it "sends prior turns as real messages, with the new turn last" do
      history = [
        { role: "user",      content: "first question" },
        { role: "assistant", content: "first reply" }
      ]

      expect(captured_body(history: history)["messages"]).to eq([
        { "role" => "user",      "content" => "first question" },
        { "role" => "assistant", "content" => "first reply" },
        { "role" => "user",      "content" => "new turn" }
      ])
    end

    it "builds the same single-message body as before when history is empty" do
      expect(captured_body["messages"]).to eq([ { "role" => "user", "content" => "new turn" } ])
    end

    it "leaves the flattened transcript out of the final turn entirely" do
      history = [ { role: "assistant", content: "prior reply" } ]

      expect(captured_body(history: history)["messages"].last["content"]).to eq("new turn")
    end
  end

  describe "#call with response_schema" do
    let(:schema) { { "type" => "object", "properties" => { "status" => { "type" => "string" } }, "required" => [ "status" ], "additionalProperties" => false } }

    def captured_body(**kwargs)
      body = nil
      conn = Faraday.new do |f|
        f.adapter :test do |stub|
          stub.post(ClaudeService::API_URL) do |env|
            body = JSON.parse(env.body)
            [ 200, {}, success_body ]
          end
        end
      end
      service.instance_variable_set(:@conn, conn)
      call_provider(service, system: "sys", prompt: "p", **kwargs)
      body
    end

    it "constrains the reply to the schema and sends no prefill" do
      body = captured_body(response_schema: schema, max_tokens: 100, purpose: "judge_section")

      expect(body["output_config"]).to eq("effort" => "high", "format" => { "type" => "json_schema", "schema" => schema })
      expect(body["messages"].last["role"]).to eq("user")
    end

    it "sends the schema beside a route's effort" do
      body = captured_body(response_schema: schema, purpose: "generate_exercise")

      expect(body["output_config"]).to eq("effort" => "medium", "format" => { "type" => "json_schema", "schema" => schema })
    end

    it "sends no format when no schema is given" do
      expect(captured_body(purpose: "judge_section")["output_config"]).not_to have_key("format")
    end
  end

  describe "an error body with a field that is not an object" do
    include_examples "a provider reading an error field that is not an object"

    it "reads a 429 whose details is a string as a rate limit and records one usage row" do
      body = { "type" => "error", "error" => { "type" => "rate_limit_error", "message" => "x", "details" => "slow down" } }
      expect { failed_logged_call(429, body, error_class: ProviderError::RateLimitError) }.to change(ApiUsage, :count).by(1)
    end
  end

  describe "a refusal reply with a field that is not an object" do
    include AuthHelpers

    let(:user) { create_user_with_key }

    def logged_refusal(stop_details)
      body = { "content" => [], "stop_reason" => "refusal", "stop_details" => stop_details,
               "usage" => { "input_tokens" => 3, "output_tokens" => 0 } }
      service.instance_variable_set(:@conn, stubbed_connection([ [ 200, body.to_json ] ]))
      request = AiService::Request.build(purpose: "duck_thread", system: "sys", prompt: "p", single_attempt: true)
      service.send(:call_and_log, user, request)
    end

    [ "cyber", [ "cyber" ], { "category" => { "name" => "cyber" } } ].each do |stop_details|
      it "raises an unspecified refusal and records one usage row when stop_details is #{stop_details.inspect}" do
        expect { expect { logged_refusal(stop_details) }.to raise_error(ProviderError::RefusalError, /\(unspecified\)/) }
          .to change(ApiUsage, :count).by(1)
        expect(ApiUsage.last.failure).to eq("refusal")
      end
    end
  end

  describe "a reply with a count or list field of the wrong shape" do
    include AuthHelpers

    let(:user) { create_user_with_key }
    let(:text_content) { [ { "type" => "text", "text" => "hello" } ] }

    def logged_reply(content: text_content, usage: { "input_tokens" => 3, "output_tokens" => 2 })
      body = { "content" => content, "stop_reason" => "end_turn", "usage" => usage }
      service.instance_variable_set(:@conn, stubbed_connection([ [ 200, body.to_json ] ]))
      request = AiService::Request.build(purpose: "duck_thread", system: "sys", prompt: "p", single_attempt: true)
      service.send(:call_and_log, user, request)
    end

    { "input_tokens" => :tokens_in, "output_tokens" => :tokens_out,
      "cache_read_input_tokens" => :cache_read_tokens, "cache_creation_input_tokens" => :cache_write_tokens }.each do |field, column|
      [ { "n" => 5 }, [ 5 ], "5", 2**40, -3 ].each do |count|
        it "counts #{field} as zero and records one usage row when it is #{count.inspect}" do
          usage = { "input_tokens" => 3, "output_tokens" => 2, field => count }

          expect { expect(logged_reply(usage: usage)).to include(text: "hello") }.to change(ApiUsage, :count).by(1)
          expect(ApiUsage.last.public_send(column)).to eq(0)
        end
      end
    end

    [ "hello", { "type" => "text", "text" => "hello" }, 7 ].each do |content|
      it "finds no text, records one usage row and leaves the caller an InvalidResponseError when content is #{content.inspect}" do
        result = nil
        expect { result = logged_reply(content: content) }.to change(ApiUsage, :count).by(1)
        expect { service.send(:text_or_raise, result, subject: "duck response") }
          .to raise_error(ProviderError::InvalidResponseError)
      end
    end

    [ { "a" => 1 }, [ 1, 2 ], 7 ].each do |text|
      it "reads no text, records one usage row and leaves every caller an InvalidResponseError when the text is #{text.inspect}" do
        allow(Rails.logger).to receive(:error)
        result = nil
        expect { result = logged_reply(content: [ { "type" => "text", "text" => text } ]) }.to change(ApiUsage, :count).by(1)

        expect { service.send(:text_or_raise, result, subject: "duck response") }.to raise_error(ProviderError::InvalidResponseError)
        expect { service.send(:parse_json_object, result[:text], subject: "verdict") }.to raise_error(ProviderError::InvalidResponseError)
      end
    end

    it "skips content blocks that are not objects and records one usage row" do
      expect { expect(logged_reply(content: [ 1, "text", nil ] + text_content)).to include(text: "hello") }
        .to change(ApiUsage, :count).by(1)
    end
  end

  describe "a reply whose token counts cannot all be read" do
    include AuthHelpers

    let(:user) { create_user_with_key }
    let(:counts) { { "input_tokens" => 1_000, "output_tokens" => 100, "cache_read_input_tokens" => 10, "cache_creation_input_tokens" => 20 } }
    let(:valid_reply) { { "content" => [ { "type" => "text", "text" => "hello" } ], "stop_reason" => "end_turn", "usage" => counts } }

    it_behaves_like "a provider reading a reply leaf of any shape",
                    count_paths: %w[input_tokens output_tokens cache_read_input_tokens cache_creation_input_tokens].map { |field| [ "usage", field ] },
                    other_paths: [ [ "usage" ], [ "content" ], [ "content", 0 ], [ "content", 0, "text" ] ],
                    required_paths: [ [ "usage" ], [ "usage", "input_tokens" ], [ "usage", "output_tokens" ] ]

    def logged_usage(usage)
      service.instance_variable_set(:@conn, stubbed_connection([ [ 200, valid_reply.merge("usage" => usage).to_json ] ]))
      service.send(:call_and_log, user, AiService::Request.build(purpose: "duck_thread", system: "sys", prompt: "p", single_attempt: true))
    end

    before { allow(Rails.logger).to receive(:warn) }

    it "stores a null cost when a count is present but not a valid count" do
      logged_usage(counts.merge("cache_read_input_tokens" => -10))

      expect(ApiUsage.last).to have_attributes(tokens_in: 1_000, cache_read_tokens: 0, cost_usd: nil)
    end

    it "stores a null cost when usage is not an object" do
      logged_usage("unknown")

      expect(ApiUsage.last).to have_attributes(tokens_in: 0, cost_usd: nil)
    end

    it "stores a null cost when the reply has no usage" do
      service.instance_variable_set(:@conn, stubbed_connection([ [ 200, valid_reply.except("usage").to_json ] ]))
      service.send(:call_and_log, user, AiService::Request.build(purpose: "duck_thread", system: "sys", prompt: "p", single_attempt: true))

      expect(ApiUsage.last).to have_attributes(tokens_in: 0, tokens_out: 0, cost_usd: nil)
      expect(Rails.logger).to have_received(:warn).with(a_string_including("[usage]", "ClaudeService", "usage is missing")).once
    end

    %w[input_tokens output_tokens].each do |field|
      it "stores a null cost when #{field} is absent or null" do
        logged_usage(counts.except(field))
        logged_usage(counts.merge(field => nil))

        expect(ApiUsage.last(2).map(&:cost_usd)).to eq([ nil, nil ])
        expect(Rails.logger).to have_received(:warn).with(a_string_including("[usage]", "ClaudeService", "#{field} is missing")).twice
      end
    end

    it "prices the call when its cache counts are absent or null" do
      logged_usage(counts.except("cache_read_input_tokens").merge("cache_creation_input_tokens" => nil))

      expect(ApiUsage.last.cost_usd).to be_positive
      expect(Rails.logger).not_to have_received(:warn)
    end
  end
end
