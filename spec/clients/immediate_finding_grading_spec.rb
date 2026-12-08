require "rails_helper"

RSpec.describe "Grading a submitted immediate finding attempt" do
  include FindingSourceFixtures

  let(:user) { User.create!(email: "immediate-grade@example.test", provider: "fake", api_keys: { "fake" => "fake-test-key" }) }
  let(:source_response) { finding_source_response(user) }
  let(:kind) { "code_review" }
  let(:source) { FindingSource.for(source_response, kind) }
  let(:practice) { source_response.finding_practices.create!(**source.to_h.slice(*FindingPractice::SOURCE_FIELDS), status: "available") }
  let(:artifact) do
    { "concept" => source.concept, "pitched_at" => "mid_level", "scenario" => "Print invoice owners.", "question" => "Review the query count.",
      "snippet" => "invoices.each { |invoice| puts invoice.owner.name }", "answer_key" => { "issue" => "PRIVATE CHECK" } }
  end
  let(:answer) { "Batch all matching owner IDs so the lookup count stays constant." }
  let(:claim) { Time.current.floor(6) }
  let(:target) { FindingJudgment.target_for(source, artifact, "puts invoice.owner.name") }
  let(:attempt) do
    practice.create_finding_practice_attempt!(status: "grading", claimed_at: claim, artifact: artifact, target: target,
      language: "ruby_rails", answer: answer)
  end
  let(:identity) { target.slice(*FindingTargetGrade::IDENTITY) }
  let(:verdict) { identity.merge("outcome" => "addressed", "artifact_quote" => target["artifact_quote"], "answer_quote" => "Batch all matching owner IDs") }
  let(:service) { FakeService.new("fake-test-key") }

  def grade(actor: user, token: claim)
    service.grade_immediate_finding(actor, attempt, claim: token)
  end

  def reply(payload)
    expect(service).to receive(:call_and_log).once do |actor, request, **|
      expect(actor).to eq(user)
      expect(request).to be_sensitive
      expect(request.purpose).to eq("review_response")
      expect(request.read_timeout).to eq(CallProfiles::REVIEW_READ_TIMEOUT)
      expect(request.prompt).to include(artifact.fetch("question"), artifact.fetch("snippet"), answer, source.criterion, "alternative")
      expect(request.prompt).not_to include("PRIVATE CHECK", source.answer_quote, source.finding_text)
      { text: payload.to_json }
    end
  end

  it "accepts an alternative that addresses the criterion and produces feedback grounded in both quotations" do
    reply("target_result" => verdict)
    expect(grade).to include("outcome" => "addressed", "feedback" => include("query"), "artifact_quote" => target["artifact_quote"],
      "answer_quote" => "Batch all matching owner IDs")
    expect(practice.reload.status).to eq("available")
    expect(attempt.reload.status).to eq("grading")
    expect(user.daily_responses.count).to eq(1)
    expect(user.concept_masteries.count).to be_zero
  end

  it "gives a criterion-specific next step for a cited miss" do
    reply("target_result" => verdict.merge("outcome" => "missed"))
    expect(grade).to include("outcome" => "missed", "feedback" => include("query"), "answer_quote" => verdict["answer_quote"])
  end

  it "returns usable abstention feedback without invented evidence" do
    reply("target_result" => identity.merge("outcome" => "insufficient_evidence"))
    result = grade
    expect(result).to include("outcome" => "insufficient_evidence", "feedback" => be_present)
    expect(result.keys).to contain_exactly("outcome", "feedback")
  end

  it "rejects invalid versions, stale identities, forged excerpts and incomplete responses" do
    [ verdict.merge("criterion_version" => 2), verdict.merge("finding_key" => "another"), verdict.merge("answer_quote" => "not in the answer"),
      verdict.merge("artifact_quote" => "old snippet"), verdict.except("answer_quote"), verdict.merge("rating" => "strong"), nil ].each do |bad|
      reply("target_result" => bad)
      expect { grade }.to raise_error(ProviderError::InvalidResponseError)
    end
  end

  it "refuses foreign owners, stale claims or dirty inputs before a provider call" do
    expect(service).not_to receive(:call_and_log)
    expect { grade(actor: User.create!(email: "other-grader@example.test")) }.to raise_error(ProviderError::InvalidResponseError)
    expect { grade(token: claim - 1.second) }.to raise_error(ProviderError::InvalidResponseError)
    attempt.answer = "Use another answer entirely."
    expect { grade }.to raise_error(ProviderError::InvalidResponseError)
    attempt.reload
    source_response.update!(ai_review: {})
    expect { grade }.to raise_error(ProviderError::InvalidResponseError)
  end

  it "rejects an artifact modified outside its quoted span and a completed or released claim before dispatch" do
    expect(service).not_to receive(:call_and_log)
    original = attempt.artifact
    attempt.update_column(:artifact, original.merge("question" => "A different assignment"))
    expect { grade }.to raise_error(ProviderError::InvalidResponseError)
    attempt.update_column(:artifact, original)
    FindingPracticeAttempt.where(id: attempt.id).update_all(status: "grading_failed", claimed_at: nil)
    expect { grade }.to raise_error(ProviderError::InvalidResponseError)
  end

  it "rejects an expired grading claim before another worker has reclaimed it" do
    attempt
    expect(service).not_to receive(:call_and_log)
    travel 2.days do
      expect { grade }.to raise_error(ProviderError::InvalidResponseError)
    end
  end

  it "skips transport when the full review call cannot fit inside the remaining claim" do
    attempt
    travel(DailyExercise::WRITE_MARGIN + 2.seconds) do
      expect { AiService.for(user).grade_immediate_finding(user, attempt, claim: claim) }.to raise_error(ProviderError::DeadlineError)
    end
    expect(user.api_usages).to be_empty
  end

  it "supports local fake-provider practice with a valid abstention" do
    expect(AiService.for(user).grade_immediate_finding(user, attempt, claim: claim)).to include("outcome" => "insufficient_evidence")
    expect(user.api_usages.pluck(:purpose, :provider)).to eq([ %w[review_response fake] ])
  end

  it "uses the explicit grading model and accounts only for the focused grading call" do
    user.update!(provider: "openai", api_keys: { "openai" => "sk-proj-local-fixture" },
      ai_model_preferences: { "default" => { "provider" => "openai", "model" => "local-grader" } })
    user.with_lock { user.ensure_provider_credential_revision!("openai") }
    ProviderModelCatalog.create!(user: user, provider: "openai", credential_revision: user.provider_credential_revision("openai"),
      entries: [ { "id" => "local-grader", "status" => "compatible", "routes" => { "grading" => { "effort" => "none" } } } ], last_success_at: Time.current)
    allow_any_instance_of(OpenaiService).to receive(:build_connection).and_wrap_original do |method|
      method.call.tap do |conn|
        conn.builder.adapter(:test) do |stub|
          stub.post(OpenaiService::API_URL) do |env|
            expect(JSON.parse(env.body).fetch("model")).to eq("local-grader")
            [ 200, {}, provider_success_body(OpenaiService, text: { target_result: verdict }.to_json) ]
          end
        end
      end
    end

    expect(AiService.for(user).grade_immediate_finding(user, attempt, claim: claim).fetch("outcome")).to eq("addressed")
    expect(user.api_usages.pluck(:purpose, :provider, :requested_model)).to eq([ %w[review_response openai local-grader] ])
  end
end
