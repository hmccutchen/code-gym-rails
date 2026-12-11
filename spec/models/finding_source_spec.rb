require "rails_helper"

RSpec.describe FindingSource do
  include FindingSourceFixtures

  let(:user) { User.create!(email: "source@example.com") }
  let(:response) { finding_source_response(user) }
  let(:review) { response.ai_review.fetch("code_review") }

  def project = described_class.for(response, "code_review")

  %w[code_review plan_review system_design debugging].each do |kind|
    it "identifies the evidenced #{kind} miss" do
      stored = finding_source_response(user, kind: kind)
      source = described_class.for(stored, kind)
      sample = FindingSourceFixtures::SAMPLES.fetch(kind)
      expect(source).to have_attributes(user_id: user.id, response_id: stored.id, essential_index: 1,
        section_key: kind, concept: sample[:concept], criterion_version: 1, criterion: sample[:criterion],
        finding_text: sample[:finding], artifact_quote: sample.fetch(:quote, sample[:artifact]), answer_quote: sample[:answer])
      expect(described_class.for(stored.reload, kind).finding_key).to eq(source.finding_key)
    end
  end

  it "takes no source from a Guided System Design section, whose work is not normal-demand evidence" do
    stored = finding_source_response(user, kind: "system_design")
    expect(described_class.for(stored, "system_design")).to be_present
    stored.daily_exercise.problem_set["system_design"]["support_mode"] = "guided"
    expect(described_class.eligible_section?(stored, "system_design")).to be(false)
    expect(described_class.for(stored, "system_design")).to be_nil
  end

  it "takes no source from a Guided Debugging section, whose work is not normal-demand evidence" do
    stored = finding_source_response(user, kind: "debugging")
    expect(described_class.for(stored, "debugging")).to be_present
    stored.daily_exercise.problem_set["debugging"]["support_mode"] = "guided"
    expect(described_class.eligible_section?(stored, "debugging")).to be(false)
    expect(described_class.for(stored, "debugging")).to be_nil
  end

  it "grounds partial writes separately from an association lookup in Code Review" do
    stored = finding_source_response(user, kind: "code_review", sample_key: "transaction_safety")
    expect(described_class.for(stored, "code_review").criterion).to eq("committing_partial_writes")
  end

  it "grounds a Coding Challenge against a visible requirement and submitted implementation" do
    stored = finding_source_response(user, kind: "challenge")
    expect(described_class.for(stored, "challenge").criterion).to eq("mutating_caller_input")
  end

  it "withholds only the exact contested original miss from future practice, retaining its assessed source" do
    original = project
    contest_missed_claim(response, index: 0)
    expect(described_class.for(response.reload, "code_review")).to eq(original)
    contest_missed_claim(response)
    expect(described_class.for(response.reload, "code_review")).to be_nil
    expect(described_class.as_graded(response, "code_review")).to eq(original)
  end

  it "keeps the finding when its section has a follow-up, and withholds it only on a formal objection" do
    original = project
    response.review_follow_ups.create!(role: :user, section: "code_review", content: "I think this conclusion is wrong.")
    expect(described_class.for(response.reload, "code_review")).to eq(original)
    expect(described_class.as_graded(response, "code_review")).to eq(original)
    contest_missed_claim(response)
    expect(described_class.for(response.reload, "code_review")).to be_nil
  end

  it "grounds historical Ruby Challenge evidence in the method that was actually submitted" do
    stored = finding_source_response(user, kind: "challenge", historical: true)
    %w[orders entries items].each do |name|
      stored.answers["challenge"] = "def arranged(#{name}); #{name}.reverse!; end"
      stored.ai_review["challenge"]["missed"][1] = "Calling `#{name}.reverse!` changes the original array in place."
      source = described_class.for(stored, "challenge")
      expect(source).to have_attributes(criterion: "mutating_caller_input", answer_quote: "#{name}.reverse!")
    end
  end

  it "refuses non-mutating, conditional, indirect and qualified historical answers" do
    stored = finding_source_response(user, kind: "challenge", historical: true)
    [ "values.dup.sort!", "values.sort", "values.sort! if enabled", "scratch = values.dup; scratch.sort!",
      "# values.sort!\n values.dup", "return values; values.sort!" ].each do |body|
      stored.answers["challenge"] = "def sorted(values); #{body}; end"
      expect(described_class.for(stored, "challenge")).to be_nil
    end
    stored.reload
    [ "It is false that `values.sort!` mutates the original array.", "The approach can avoid an in-place change.",
      "`values.sort!` does not change the input array." ].each do |miss|
      stored.ai_review["challenge"]["missed"][1] = miss
      expect(described_class.for(stored, "challenge")).to be_nil
    end
  end

  it "withholds historical challenges with a malformed or conditional requirement" do
    stored = finding_source_response(user, kind: "challenge", historical: true)
    [ 42, [], {}, "You need not return a sorted copy without changing the original array." ].each do |question|
      stored.daily_exercise.problem_set.fetch("challenge")["question"] = question
      expect(described_class.for(stored, "challenge")).to be_nil
    end
  end

  it "abstains on historical narrative without a mechanical check" do
    stored = finding_source_response(user, historical: true)
    expect(described_class.for(stored, "code_review")).to be_nil
  end

  it "binds the identity to the answer and exercise outside the excerpts" do
    key = project.finding_key
    response.answers["code_review"] += " An additional argument."
    expect(project.finding_key).not_to eq(key)
    response.reload
    response.daily_exercise.problem_set.fetch("code_review")["question"] = "Evaluate a different requirement."
    expect(project.finding_key).not_to eq(key)
  end

  it "rejects contradictory grades, ambiguous gaps and misplaced original evidence" do
    original = review.deep_dup
    [
      { "rating" => "strong" }, { "essential_gaps" => [ 0, 1 ] }, { "rubric" => 0 }, { "ungradable" => true },
      { "graded_prose" => { "missed" => [ "different" ], "essential_gaps" => [ 0 ] } }
    ].each do |change|
      response.ai_review = { "code_review" => original.merge(change) }
      expect(project).to be_nil
    end
  end

  it "does not substitute legacy inference for an invalid supplied citation" do
    proposal = review.fetch("finding_source")
    [
      { "essential_index" => 0 }, { "criterion_version" => 2 }, { "criterion" => "unrequested_behavior_change" },
      { "artifact_quote" => "not shown" }, { "answer_quote" => "" }, { "answer_quote" => "a" * 241 },
      { "answer_key" => "another source" }
    ].each do |change|
      review["finding_source"] = proposal.merge(change)
      expect(project).to be_nil
    end
  end

  it "ignores hidden fields, duplicate occurrences and malformed historical content" do
    data = response.daily_exercise.problem_set.fetch("code_review")
    quote = data.delete("snippet")
    data["answer_key"] = { "evidence" => quote }
    expect(project).to be_nil
    data["snippet"] = [ quote, quote ].join("\n")
    expect(project).to be_nil
    review.delete("finding_source")
    data["snippet"] = quote
    review["missed"][1] = "This answer misses an important point."
    expect(project).to be_nil
  end

  it "ignores unsubmitted, unanswered, mismatched owner or mismatched concept evidence" do
    response.submitted_at = nil
    expect(project).to be_nil
    response.reload
    response.answers = {}
    expect(project).to be_nil
    response.reload
    response.concept_tags["code_review"] = "other"
    expect(project).to be_nil
    response.reload
    response.daily_exercise.user_id = response.user_id + 1
    expect(project).to be_nil
  end

  it "keeps the source identity tied to the reviewed contribution" do
    prior = project.finding_key
    review["missed"][1] = review["missed"][1].sub("can issue", "will issue")
    expect(project.finding_key).not_to eq(prior)
  end
end
