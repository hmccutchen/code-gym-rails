require "rails_helper"

RSpec.describe RecallJudgePrompt do
  let(:sections) { { "architecture" => { "title" => "Pick a search tool", "question" => "Which option fits?", "answer_key" => "SENTINEL-KEY" } } }
  let(:choices) { [ { "id" => "a", "text" => "Sorting in Ruby" }, { "id" => "b", "text" => "Loading each author in the loop" } ] }

  def request = described_class.generate(stem: "What makes the query count grow?", choices: choices, sections: sections)

  it "renders the blind solve exactly as recorded" do
    expect(request.keys).to eq(%i[response_schema system prompt])
    expect(request[:response_schema]).to eq(RecallJudgment.schema)
    expect_prompt_snapshot("recall_judge__system", request[:system])
    expect_prompt_snapshot("recall_judge__prompt", request[:prompt])
  end

  it "is never told the answer or the explanation, because it takes only the stem, the choices and today's sections" do
    expect(described_class.method(:generate).parameters).to eq([ [ :keyreq, :stem ], [ :keyreq, :choices ], [ :keyreq, :sections ] ])
    expect(request[:prompt]).not_to include("SENTINEL")
  end
end
