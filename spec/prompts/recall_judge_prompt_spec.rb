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

  it "carries no Guided Architecture reference, which recall's captured sections still hold" do
    guided = ProblemSetIngest.call({ "architecture" => FakeService::Architecture::GUIDED.deep_dup }, language: "ruby_rails",
      expected_keys: [ "architecture" ], daily: DailyKinds::DEFAULT, pitched_at: { "architecture" => "junior" },
      support_modes: { "architecture" => "guided" }).problem_set.fetch("architecture")
    reference = FakeService::Architecture::GUIDED.fetch("reference")
    prompt = described_class.generate(stem: "What makes the query count grow?", choices: choices,
      sections: { "architecture" => ExerciseSection.section_without_answer_keys(guided) })[:prompt]

    expect(prompt).to include(guided["parts"].first["prompt"])
    expect(prompt).not_to include(reference["tagline"], reference["explanation"], reference["senior_lens"], *reference["tradeoffs"])
  end

  it "is never told the answer or the explanation, because it takes only the stem, the choices and today's sections" do
    expect(described_class.method(:generate).parameters).to eq([ [ :keyreq, :stem ], [ :keyreq, :choices ], [ :keyreq, :sections ] ])
    expect(request[:prompt]).not_to include("SENTINEL")
  end
end
