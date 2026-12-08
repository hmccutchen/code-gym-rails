require "rails_helper"

RSpec.describe FindingTargetGrade do
  include FindingSourceFixtures

  let(:user) { User.create!(email: "target-grade@example.test", provider: "fake", api_keys: { "fake" => "local-key" }) }
  let(:kind) { "code_review" }
  let(:artifact) { "orders.each { |order| puts order.customer.name }" }
  let(:answer) { "Batching customers by ID also avoids one lookup per order." }
  let(:section) { { "snippet" => artifact, "question" => "How would this scale?", "pitched_at" => "mid_level", "concept" => "n_plus_one" } }
  let(:source_response) { finding_source_response(user, date: Date.yesterday) }
  let(:response) { submission(Date.current) }
  let(:exercise) { response.daily_exercise }
  let(:criterion) { "per_parent_association_query" }
  let(:finding) { FindingSource.for(source_response, kind) }
  let(:target) do
    { "user_id" => user.id, "source_response_id" => source_response.id, "source_section_key" => kind,
      "finding_key" => finding.finding_key, "criterion" => criterion, "criterion_version" => 1, "section_key" => kind,
      "artifact_quote" => "order.customer.name", "artifact_digest" => FindingJudgment.digest(section) }
  end
  let(:raw) { { "rating" => "developing", "missed" => [ "An unrelated issue remains." ], "target_result" => verdict } }
  let(:verdict) do
    target.slice("finding_key", "criterion", "criterion_version").merge("outcome" => "addressed",
      "artifact_quote" => target.fetch("artifact_quote"), "answer_quote" => "Batching customers by ID")
  end

  def submission(date)
    daily = DailyExercise.create!(user: user, date: date, generated_at: Time.current, language: "ruby_rails",
      problem_set: { kind => section }, section_order: [ kind ])
    DailyResponse.create!(user: user, daily_exercise: daily, date: date, answers: { kind => answer }, concept_tags: { kind => "n_plus_one" }, submitted_at: Time.current)
  end

  def bound_target(candidate = target)
    described_class.for(user: user, exercise: exercise, response: response, section: kind, target: candidate)
  end

  before do
    response.claim_reviewing!
  end

  it "keeps grounded equivalent reasoning even when another essential item was missed" do
    bound = bound_target
    expect(FindingTargetPrompt.render(bound)).to include("alternative", "insufficient_evidence")
    result = described_class.apply(raw, bound)
    expect(result.except("target_result")).to eq(raw.except("target_result"))
    expect(result["target_result"]).to include(verdict.merge("response_id" => response.id, "artifact_digest" => target["artifact_digest"]))
  end

  it "keeps a sound ordinary grade when optional evidence is missing, malformed, stale or ungrounded" do
    bound = bound_target
    [ nil, "bad", verdict.merge("criterion_version" => 9), verdict.merge("finding_key" => "x"),
      verdict.merge("answer_quote" => "missing answer text"), verdict.merge("artifact_quote" => "from an older example"),
      verdict.merge("outcome" => "mastered"), verdict.merge("rubric" => 9), verdict.merge("answer_quote" => " ") ].each do |invalid|
      expect(described_class.apply(raw.merge("target_result" => invalid), bound)).to eq(raw.except("target_result"))
    end
    expect(described_class.apply(raw, nil)).to eq(raw.except("target_result"))
    expect(described_class.apply(raw.except("rating"), bound)).not_to have_key("target_result")
    expect(described_class.apply(raw.merge("ungradable" => true), bound)).not_to have_key("target_result")
  end

  it "accepts a grounded miss or an explicit abstention" do
    bound = bound_target
    expect(described_class.apply(raw.merge("target_result" => verdict.merge("outcome" => "missed")), bound)
      .dig("target_result", "outcome")).to eq("missed")
    abstention = verdict.except("artifact_quote", "answer_quote").merge("outcome" => "insufficient_evidence")
    expect(described_class.apply(raw.merge("target_result" => abstention), bound).dig("target_result", "outcome")).to eq("insufficient_evidence")
  end

  it "uses the ordinary review call and silently drops an unsolicited result" do
    service = FakeService.new("local-key")
    allow(service).to receive(:fresh_service).and_return(service)
    requests = []
    allow(service).to receive(:call_and_log) do |_user, request|
      requests << request
      { text: (request.purpose == "review_response" ? raw.merge("essential_gaps" => [ 0 ]) : {}).to_json }
    end
    stub_env("REVIEW_PROSE_JUDGE" => "0")

    targeted = service.review_sections(user, exercise, response, sections: [ kind ], finding_target: target).fetch(kind)
    ordinary = service.review_sections(user, exercise, response, sections: [ kind ]).fetch(kind)
    expect(targeted).to include(ok: true, review: a_hash_including("rating" => "developing", "target_result" => include("outcome" => "addressed")))
    expect(ordinary.fetch(:review)).to eq(targeted.fetch(:review).except("target_result"))
    grades = requests.select { |request| request.purpose == "review_response" }
    expect(grades.length).to eq(2)
    expect(grades.first).to be_sensitive
    expect(grades.first.prompt).to include(criterion)
    expect(grades.last.prompt).not_to include(criterion, "target_result")
  end

  it "uses the learner's explicit grading route once for the target and the ordinary grade" do
    user.update!(provider: "openai", api_keys: { "openai" => "sk-proj-local-fixture" },
      ai_model_preferences: { "default" => { "provider" => "openai", "model" => "local-grader" } })
    user.with_lock { user.ensure_provider_credential_revision!("openai") }
    ProviderModelCatalog.create!(user: user, provider: "openai", credential_revision: user.provider_credential_revision("openai"),
      entries: [ { "id" => "local-grader", "status" => "compatible", "routes" => { "grading" => { "effort" => "none" } } } ],
      last_success_at: Time.current)
    stub_env("REVIEW_PROSE_JUDGE" => "0")
    allow_any_instance_of(OpenaiService).to receive(:build_connection).and_wrap_original do |method|
      method.call.tap do |connection|
        connection.builder.adapter(:test) do |stub|
          stub.post(OpenaiService::API_URL) do |env|
            payload = JSON.parse(env.body)
            expect(payload.fetch("model")).to eq("local-grader")
            text = payload.fetch("input").to_json.include?("target_result") ? raw.merge("essential_gaps" => [ 0 ]) : {}
            [ 200, {}, provider_success_body(OpenaiService, text: text.to_json) ]
          end
        end
      end
    end

    grade = AiService.for(user).review_sections(user, exercise, response, sections: [ kind ], finding_target: target).fetch(kind)
    expect(grade.dig(:review, "target_result", "outcome")).to eq("addressed")
    expect(user.api_usages.where(purpose: "review_response").pluck(:provider, :requested_model)).to eq([ %w[openai local-grader] ])
  end

  it "refuses a target borrowed from another learner, a changed source assessment or the wrong concept" do
    other = User.create!(email: "other-target@example.test")
    other_source = finding_source_response(other, date: Date.yesterday)
    expect(bound_target(target.merge("source_response_id" => other_source.id))).to be_nil

    response.update!(concept_tags: { kind => "transaction_safety" })
    expect(bound_target).to be_nil
    response.update!(concept_tags: { kind => "n_plus_one" })

    original_target = target
    source_response.update!(ai_review: { kind => { "rating" => "solid" } })
    expect(bound_target(original_target)).to be_nil
  end

  it "requires the same frozen source, target artifact, answer and claimed submission" do
    expect(bound_target(target.merge("user_id" => -1))).to be_nil
    expect(bound_target(target.merge("source_response_id" => response.id))).to be_nil
    expect(bound_target(target.merge("artifact_digest" => "old"))).to be_nil
    expect(bound_target(target.merge("criterion_version" => 2))).to be_nil
    response.answers = { kind => "a different answer" }
    expect(bound_target).to be_nil
    response.reload
    exercise.problem_set = { kind => section.merge("question" => "What else?") }
    expect(bound_target).to be_nil
    exercise.reload
    response.update_column(:reviewing_since, nil)
    expect(bound_target).to be_nil
  end
end
