require "rails_helper"

RSpec.describe ExerciseSection::CodeReview::PrReview::Generation do
  let(:kind) { ExerciseSection::CodeReview }
  let(:pr_review) { ExerciseSection::CodeReview::PrReview }

  def prompt(mode)
    [ kind.generation_guidance(vocabulary: [ "service_objects" ], label: "Ruby on Rails", mode: :pr_review, file_range: 2..2,
                               pr_review_target: "flawed", support_mode: mode),
      kind.schema_fragment(label: "Ruby on Rails", file_range: 2..2, mode: :pr_review, support_mode: mode) ].join("\n")
  end

  def schema_line(field) = described_class.schema_fragment.lines.find { |line| line.include?(%("#{field}":)) }

  modes = [ nil, ExerciseSection::SupportModes::GUIDED ]

  {
    "MAX_QUESTION_LENGTH" => "question", "MAX_SCENARIO_LENGTH" => "scenario", "MAX_REQUIREMENT_LENGTH" => "requirements",
    "MAX_REASON_LENGTH" => "reason"
  }.each do |constant, field|
    it "asks for 80% of #{constant} on the #{field}, so changing the constant changes the prompt and the check keeps the limit" do
      stub_const("ExerciseSection::CodeReview::PrReview::#{constant}", 1000)

      expect(schema_line(field)).to include("at most 800 characters")
      expect(schema_line(field)).not_to include("1000")
      modes.each { |mode| expect(prompt(mode)).to include("at most 800 characters") }
    end
  end

  it "asks for 80% of MAX_OUTCOME_LENGTH on both behavior results" do
    stub_const("ExerciseSection::CodeReview::PrReview::MAX_OUTCOME_LENGTH", 1000)

    expect(schema_line("behavior").scan("at most 800 characters").size).to eq(2)
  end

  it "keeps the real limit on a copied evidence quote" do
    stub_const("ExerciseSection::CodeReview::PrReview::MAX_QUOTE_LENGTH", 987)

    expect(schema_line("quote")).to include("at most 987 characters")
  end

  it "derives every prose target from its limit by one rule" do
    expect(pr_review.prose_target(400)).to eq(320)
    expect(pr_review.prose_target(pr_review::MAX_OUTCOME_LENGTH)).to eq(64)
  end

  it "says the behavior results are JSON strings" do
    modes.each { |mode| expect(prompt(mode)).to include(%(Its "expected" and "observed" are JSON strings)) }
  end

  it "tells the provider to leave out the hint and diagram fields the PR Review check refuses" do
    modes.each { |mode| expect(prompt(mode)).to include(%(Leave out "teaching_note" and "diagram")) }
    section = FakeService::PrReview.section("flawed")
    expect(pr_review.context_failure(section, file_parts: kind::FILE_PARTS)).to be_nil
    %w[teaching_note diagram].each do |field|
      expect(pr_review.context_failure(section.merge(field => "x"), file_parts: kind::FILE_PARTS)).to eq("unexpected_field")
    end
  end

  it "states the requirement and evidence counts from the ranges the checks read" do
    stub_const("ExerciseSection::CodeReview::PrReview::REQUIREMENT_COUNT", 2..5)
    stub_const("ExerciseSection::CodeReview::PrReview::EVIDENCE_COUNT", 1..4)

    modes.each do |mode|
      expect(prompt(mode)).to include("2 to 5 short and checkable requirements", "give 2 to 5 checkable requirements",
                                      "Give 1 to 4 evidence entries")
    end
  end

  it "leaves the files' combined line cap unstated only while two files at the per-file cap stay under it" do
    expect(pr_review::FILE_RANGE.end * kind::MAX_FILE_LINES).to be <= kind::MAX_SNIPPET_LINES
  end

  it "states the path rule PATH_PATTERN holds, from the one wording beside it, with the length limit" do
    expect(schema_line("file_1_path")).to include(pr_review::PATH_RULE, "at most #{kind::MAX_PATH_LENGTH} characters")
    expect(pr_review::PATH_RULE).to include(pr_review::PATH_EXAMPLE)
    expect(pr_review::PATH_EXAMPLE).to match(pr_review::PATH_PATTERN)
    %w[lib/order_total.rb app/order_total.rb app/services/order_total.js app/services/order.total.rb].each do |path|
      expect(path).not_to match(pr_review::PATH_PATTERN)
    end
  end

  it "names the key's and the behavior record's exact fields and the private cases from their constants" do
    keys = pr_review::KEY_FIELDS.map { |field| %("#{field}") }.to_sentence(last_word_connector: " and ")
    behavior = pr_review::BEHAVIOR_FIELDS.map { |field| %("#{field}") }.to_sentence(last_word_connector: " and ")

    modes.each do |mode|
      expect(prompt(mode)).to include("answer_key holds exactly #{keys}", "behavior holds exactly #{behavior}",
                                      %("requirement" is a whole number from 1 to the number of requirements, never a string))
    end
    expect(schema_line("case")).to include(pr_review::CASES.join(" or "))
  end

  it "states the whole-line rule for evidence and changed-line quotes, and forbids fields beyond the schema" do
    modes.each do |mode|
      expect(prompt(mode)).to include(
        "each holding exactly #{pr_review::EVIDENCE_FIELDS.map { |field| %("#{field}") }.join(' and ')}, no two quoting the same line",
        "one whole line copied from that file's code, without backticks and never part of a line, and a line that appears only once in that file",
        "Each changed-line entry is one whole line copied from its file's code, a line that appears only once in that file.",
        "Return only the code_review fields the schema shows, and no other field."
      )
    end
  end

  it "states the line-break rule that every short text check holds" do
    modes.each { |mode| expect(prompt(mode)).to include("on one line, with no line break") }
  end
end
