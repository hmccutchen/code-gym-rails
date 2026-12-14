require "rails_helper"

RSpec.describe RecallQuestionPrompt do
  let(:sections) do
    { "architecture" => { "concept" => "build_vs_buy", "title" => "Pick a search tool", "scenario" => "A team needs search.",
                          "question" => "Which option fits?", "options" => [ "Build", "Buy" ] },
      "plan_review" => { "concept" => "silent_behavior_change", "plan_excerpt" => "1. Drop the old flag.",
                         "planted_ambiguities" => [ "SENTINEL-AMBIGUITY" ], "answer_key" => { "issue" => "SENTINEL-KEY" } } }
  end

  def request(purpose: "reinforcement", criterion: "Trace how reading an unloaded association issues a query per parent.")
    described_class.generate(concept: "n_plus_one", purpose: purpose, criterion: criterion, coach: "Rails", sections: sections)
  end

  it "renders the question request exactly as recorded" do
    expect(request.keys).to eq(%i[system prompt])
    expect_prompt_snapshot("recall_question__system", request[:system])
    expect_prompt_snapshot("recall_question__reinforcement", request[:prompt])
    expect_prompt_snapshot("recall_question__retention", request(purpose: "retention", criterion: nil)[:prompt])
  end

  it "shows today's sections only through their public text, never an answer key or a hidden concept" do
    prompt = request[:prompt]
    expect(prompt).to include("Pick a search tool", "1. Drop the old flag.")
    expect(prompt).not_to include("SENTINEL", "silent_behavior_change", "build_vs_buy")
  end

  it "carries no Guided Architecture reference, which recall's captured sections still hold" do
    guided = ProblemSetIngest.call({ "architecture" => FakeService::Architecture::GUIDED.deep_dup }, language: "ruby_rails",
      expected_keys: [ "architecture" ], daily: DailyKinds::DEFAULT, pitched_at: { "architecture" => "junior" },
      support_modes: { "architecture" => "guided" }).problem_set.fetch("architecture")
    captured = ExerciseSection.section_without_answer_keys(guided)
    reference = FakeService::Architecture::GUIDED.fetch("reference")
    prompt = described_class.generate(concept: "n_plus_one", purpose: "retention", criterion: nil, coach: "Rails",
      sections: { "architecture" => captured })[:prompt]

    expect(captured).to include("reference")
    expect(prompt).to include(guided["parts"].first["prompt"])
    expect(prompt).not_to include(reference["tagline"], reference["explanation"], reference["senior_lens"], *reference["tradeoffs"])
  end

  it "takes only the objective's values, the coach and today's sections" do
    expect(described_class.method(:generate).parameters)
      .to eq([ [ :keyreq, :concept ], [ :keyreq, :purpose ], [ :keyreq, :criterion ], [ :keyreq, :coach ], [ :keyreq, :sections ] ])
  end

  it "states the limits the boundary enforces and carries the plain-language standard" do
    expect(described_class::SYSTEM).to include(PromptStandards::PLAIN_LANGUAGE_STANDARD)
      .and include("at most #{RecallGeneratedQuestion::STEM_LIMIT} characters")
    expect(described_class::PURPOSE_LINES.keys).to eq(RecallGeneratedQuestion::PURPOSES)
  end
end
