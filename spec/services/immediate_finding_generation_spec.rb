require "rails_helper"

RSpec.describe "Immediate finding generation" do
  include FindingSourceFixtures

  let(:owner) { User.create!(email: "immediate-generation@example.com", provider: "fake", skill_level: "mid_level") }
  let(:kind) { "code_review" }
  let(:response) { finding_source_response(owner, kind: kind) }
  let(:source) { FindingSource.for(response, kind) }
  let(:service) { FakeService.new("fake") }
  let(:requests) { [] }
  let(:question) { "What changes as more line items enter this report? Cite the relevant operation." }
  let(:artifact) { "line_items.sum { |item| item.vendor.charges.count }" }
  let(:proposed) { { "snippet" => artifact, "teaching_note" => "Secret solution", "unknown" => "unexpected field" } }
  let(:quote) { "item.vendor.charges.count" }
  let(:judgments) { [ { "status" => "keep", "criterion" => source.criterion, "artifact_quote" => quote } ] }
  let(:deadline) { GenerationDeadline.new(20.minutes.from_now) }

  def generate(user: owner, language: "ruby_rails", cutoff: deadline)
    service.generate_judged_exercise(user, language: language, deadline: cutoff, finding_source: source, immediate: true)
  end

  before do
    allow(service).to receive(:fresh_service).and_return(service)
    allow(service).to receive(:call) do |request|
      requests << request
      reply = if request.purpose == "judge_section"
        judgments.shift
      else
        { kind => proposed.merge("question" => question, "concept" => source.concept) }
      end
      { text: reply.to_json, model: "fake", input_tokens: 0, output_tokens: 0, cache_read_tokens: 0, cache_write_tokens: 0 }
    end
  end

  it "delivers the independently judged compact section at the locked level without a day, history, suggestion or mastery write" do
    owner.update!(locked_section_kinds: [ kind ], section_kind_levels: { kind => "senior" })
    source
    expect(DailyPlan).not_to receive(:for)
    expect(owner).not_to receive(:recent_performance)
    expect(owner).not_to receive(:recent_delivered_content)
    before_counts = [ DailyExercise, DailyResponse, ConceptMastery, SuggestedConcept ].map(&:count)
    result = generate
    section = result.problem_set.fetch(kind)
    expect(section).to eq("snippet" => artifact, "question" => question, "pitched_at" => "senior", "concept" => source.concept)
    expect(result.finding_target).to eq(FindingJudgment.target_for(source, section, quote))
    expect(requests.map(&:purpose)).to eq(%w[generate_exercise judge_section])
    draft, judge = requests
    expect(draft.prompt).to include("two to five minutes", source.concept, "senior")
    expect(judge.system).to include("senior (locked", "two to five minutes")
    expect(JSON.parse(judge.prompt).fetch("proposed_exercise")).to eq(ImmediateFindingPlan.public_fields(section))
    expect([ draft.prompt, judge.prompt ].join).not_to include(source.answer_quote, source.finding_text, source.finding_key, "Secret solution")
    expect([ DailyExercise, DailyResponse, ConceptMastery, SuggestedConcept ].map(&:count)).to eq(before_counts)
  end

  context "with a partial-write finding" do
    let(:response) { finding_source_response(owner, kind: kind, sample_key: "transaction_safety") }
    let(:artifact) { "cart_items.each(&:save!)\nreceipt.update!(sent: true)" }
    let(:quote) { "receipt.update!(sent: true)" }

    it "binds the write-failure case to its separate code-review criterion" do
      result = generate
      expect(result.finding_target).to include("criterion" => "committing_partial_writes", "artifact_quote" => quote)
    end
  end

  context "with a public section too long for a short application" do
    let(:question) { "question " * FindingCriterion::MAX_ARTIFACT }

    it "refuses the draft before judging or exposing it" do
      expect { generate }.to raise_error(ProviderError::InvalidResponseError, /short application/)
      expect(requests.map(&:purpose)).to eq(%w[generate_exercise])
    end
  end

  describe "a public field that is not the type the shape declares" do
    bases = {
      "code_review" => { "snippet" => "line_items.sum { |item| item.vendor.charges.count }" },
      "plan_review" => { "plan_excerpt" => "Keep accepting blank transfers under the old endpoint. Proposed: reject all blank transfers." },
      "challenge" => { "starter_code" => "def pair(numbers)\nend" },
      "system_design" => { "scenario" => "Freezers in a lab report temperatures every minute.",
                           "functional_requirements" => [ "Page the on-call engineer.", "Page once per incident." ],
                           "constraints" => [ "The gateway resends readings.", "A page must go out within two minutes." ],
                           "answer_key" => { "reference_design" => "Secret solution" } }
    }
    [ [ "code_review", "question", [ "What breaks?" ] ], [ "code_review", "title", [ "A title" ] ],
      [ "code_review", "scenario", [ "A scenario" ] ], [ "plan_review", "question", [ "What breaks?" ] ],
      [ "challenge", "starter_code", [ "def pair(numbers)\nend" ] ], [ "system_design", "scenario", [ "Freezers report." ] ],
      [ "system_design", "functional_requirements", "Page the on-call engineer." ],
      [ "system_design", "constraints", [ [ "The gateway resends readings." ] ] ] ].each do |section_kind, field, value|
      context "with #{field} as #{value.inspect} on #{section_kind}" do
        let(:kind) { section_kind }
        let(:proposed) { bases.fetch(section_kind).merge(field => value) }
        let(:question) { field == "question" ? value : "What changes as the input grows?" }

        it "refuses the draft before judging or exposing it" do
          expect { generate }.to raise_error(ProviderError::InvalidResponseError, /short application|usable/)
          expect(requests.map(&:purpose)).to eq(%w[generate_exercise])
        end
      end
    end
  end

  it "returns a recoverable provider failure if the expected section was omitted" do
    allow(service).to receive(:call).and_return(text: { "pattern" => { "question" => "Another exercise" } }.to_json,
      model: "fake", input_tokens: 0, output_tokens: 0, cache_read_tokens: 0, cache_write_tokens: 0)
    expect { generate }.to raise_error(ProviderError::InvalidResponseError, /omitted intended section/)
  end

  context "when ingest drops the only section" do
    let(:proposed) { { "snippet" => "" } }

    it "returns a recoverable failure for the attempt lifecycle" do
      expect { generate }.to raise_error(ProviderError::UnusableSectionError, /No usable section/)
      expect(requests.map(&:purpose)).to eq(%w[generate_exercise])
    end
  end

  context "with a fresh plan review" do
    let(:kind) { "plan_review" }
    let(:artifact) { "Keep accepting blank transfers under the old endpoint. Proposed: reject all blank transfers during migration." }
    let(:proposed) { { "plan_excerpt" => artifact } }
    let(:quote) { "reject all blank transfers" }

    it "uses the original language even for a language-independent concept" do
      owner.update!(language: "mixed")
      expect { generate(language: "javascript") }
        .to raise_error(ImmediateFindingPlan::Ineligible)
      expect(requests).to be_empty
      expect(generate.problem_set.keys).to eq([ kind ])
      owner.update!(language: "javascript")
      expect { generate }.to raise_error(ImmediateFindingPlan::Ineligible)
    end

    it "keeps the new plan excerpt and its grounded criterion" do
      result = generate
      expect(result.problem_set.fetch(kind)).to include("plan_excerpt" => artifact)
      expect(result.finding_target).to include("criterion" => source.criterion, "artifact_quote" => quote)
    end
  end

  context "with a code-writing challenge" do
    let(:kind) { "challenge" }
    let(:question) { "Group the numbers into pairs without modifying the provided array." }
    let(:proposed) { { "starter_code" => "def pair(numbers)\nend" } }
    let(:quote) { "without modifying the provided array" }

    it "keeps the implementation task and its starter" do
      result = generate
      expect(result.problem_set.fetch(kind)).to include("question" => question, "starter_code" => include("def pair"))
      expect(result.finding_target).to include("criterion" => source.criterion)
    end
  end

  context "with an Independent Debugging finding" do
    let(:kind) { "debugging" }

    it "offers no immediate attempt and drafts nothing, though the source is otherwise eligible" do
      expect(source).to be_present
      expect(ImmediateFindingPlan.eligible?(user: owner, source: source, language: "ruby_rails")).to be(false)
      expect { generate }.to raise_error(ImmediateFindingPlan::Ineligible)
      expect(requests).to be_empty

      allow(ExerciseSection::Debugging).to receive(:immediate_finding?).and_return(true)
      expect(ImmediateFindingPlan.eligible?(user: owner, source: source, language: "ruby_rails")).to be(true)
    end
  end

  context "with an Independent System Design finding" do
    let(:kind) { "system_design" }
    let(:question) { "Design how the alert service handles each sensor reading from arrival to page." }
    let(:requirements) { [ "Page the on-call engineer when a freezer warms past its limit.", "Page once per incident." ] }
    let(:constraints) { [ "The sensor gateway resends a reading it has not seen acknowledged.", "A page must go out within two minutes." ] }
    let(:proposed) do
      { "scenario" => "Freezers in a lab report temperatures every minute.", "functional_requirements" => requirements,
        "constraints" => constraints, "answer_key" => { "reference_design" => "Secret solution" } }
    end
    let(:quote) { "resends a reading it has not seen acknowledged" }

    it "asks for and keeps the requirement and constraint lists beside the anchor, with no answer key" do
      result = generate
      section = result.problem_set.fetch(kind)
      expect(section).to include("functional_requirements" => requirements, "constraints" => constraints, "question" => question)
      expect(section).not_to include("answer_key")
      expect(result.finding_target).to include("criterion" => source.criterion, "artifact_quote" => quote)
      shape = JSON.parse(requests.first.prompt[/Return JSON using this shape: (.+)\.$/, 1]).fetch(kind)
      expect(shape).to include("functional_requirements" => [ "string" ], "constraints" => [ "string" ], "question" => "string",
        "answer_key" => { "reference_design" => "string" })
      expect(JSON.parse(requests.last.prompt).fetch("proposed_exercise")).to include("functional_requirements" => requirements,
        "constraints" => constraints)
      expect(requests.last.prompt).not_to include("Secret solution")
    end
  end

  context "when the judge's provider rejects billing on the default route" do
    it "returns the billing failure for the attempt page" do
      allow(service).to receive(:judge_section).and_raise(ProviderError::BillingError)
      expect { generate }.to raise_error(ProviderError::BillingError)
    end
  end

  context "when the independent judge refuses the draft" do
    let(:judgments) { [ { "status" => "reject" }, { "status" => "reject" } ] }

    it "bounds a fresh retry to one additional draft and judgment, and returns no unjudged fallback" do
      expect { generate }.to raise_error(ProviderError::AllSectionsRejectedError)
      expect(requests.map(&:purpose)).to eq(%w[generate_exercise judge_section retry_section judge_section])
      expect(requests[2].prompt).to include("two to five minutes", source.concept)
    end
  end

  it "accepts the page's batch of paused concepts and rejects other owners before drafting" do
    expect(ImmediateFindingPlan.eligible?(user: owner, source: source, language: "ruby_rails",
      paused_concepts: [ [ source.bucket, source.concept ] ].to_set)).to be(false)
    another = User.create!(email: "other-immediate-generation@example.com")
    expect { generate(user: another) }
      .to raise_error(ImmediateFindingPlan::Ineligible)
    expect(requests).to be_empty
  end

  it "checks eligibility before dispatch" do
    owner.concept_masteries.create!(language: source.bucket, concept: source.concept, tier: "paused")
    expect(ImmediateFindingPlan.eligible?(user: owner, source: source, language: "ruby_rails")).to be(false)
    expect { generate }.to raise_error(ImmediateFindingPlan::Ineligible)
    expect(requests).to be_empty
  end

  it "refuses a deadline that cannot accommodate the full first judgment before paying for the draft" do
    deadline = GenerationDeadline.new((CallProfiles.worst_case_seconds_for("generate_exercise") + 1).seconds.from_now)
    expect { generate(cutoff: deadline) }
      .to raise_error(ProviderError::DeadlineError)
    expect(requests).to be_empty
  end
end
