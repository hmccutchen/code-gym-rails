require "rails_helper"

RSpec.describe AiService, "recall questions", type: :model do
  let(:user) { create_fake_provider_user }
  let(:service) { AiService.for(user) }
  let(:question_id) { SecureRandom.uuid }
  let(:sections) { { "architecture" => { "title" => "Pick a search tool", "question" => "Which option fits?", "answer_key" => "SENTINEL-KEY" } } }
  let(:objective) do
    RecallObjectives::Objective.new(concept: "n_plus_one", bucket: "ruby_rails", purpose: "reinforcement",
      criterion: "per_parent_association_query", criterion_version: 1, finding_key: "key")
  end

  def requests
    sent = []
    allow_any_instance_of(FakeService).to receive(:call).and_wrap_original { |original, request| sent << request; original.call(request) }
    yield
    sent
  end

  def generate = service.generate_recall_question(user, objective: objective, sections: sections, question_id: question_id)

  it "pins what each call may be handed, so neither sees learner notes, levels or an answer before review" do
    expect(AiService.instance_method(:generate_recall_question).parameters)
      .to eq([ %i[req user], %i[keyreq objective], %i[keyreq sections], %i[keyreq question_id] ])
    expect(AiService.instance_method(:judge_recall_question).parameters)
      .to eq([ %i[req user], %i[keyreq stem], %i[keyreq choices], %i[keyreq sections] ])
  end

  it "writes a question through the ingest boundary, naming the missed point and never today's answer key" do
    payload = nil
    sent = requests { payload = generate }

    expect(RecallGeneratedQuestion.load(id: question_id, version: 1, payload: payload)).to have_attributes(concept: "n_plus_one", purpose: "reinforcement")
    expect(sent.sole.purpose).to eq("generate_recall_question")
    expect(sent.sole.prompt).to include(FindingCriterion.find("per_parent_association_query", version: 1).description, "Pick a search tool")
    expect(sent.sole.prompt).not_to include("SENTINEL")
    expect(ApiUsage.where(user: user).pluck(:purpose)).to eq([ "generate_recall_question" ])
  end

  it "solves the question blind and accepts the fake's own correct answer" do
    payload = generate
    verdict = nil
    sent = requests { verdict = service.judge_recall_question(user, stem: payload["stem"], choices: payload["choices"], sections: sections) }

    expect(verdict.accepts?(payload["correct_choice_id"])).to be(true)
    expect(sent.sole.response_schema).to eq(RecallJudgment.schema)
    expect(sent.sole.prompt).not_to include(payload["explanation"], "SENTINEL")
  end

  it "refuses a question that fails the boundary and a verdict that fails its schema" do
    stub_const("FakeService::REPLIES", FakeService::REPLIES.merge(
      "generate_recall_question" => FakeService::Recall::QUESTION.merge("distractors" => []).to_json,
      "judge_recall_question" => { "choice_id" => "z" }.to_json
    ))

    expect { generate }.to raise_error(ProviderError::InvalidResponseError)
    expect { service.judge_recall_question(user, stem: "Q?", choices: [], sections: sections) }.to raise_error(ProviderError::InvalidResponseError)
  end
end
