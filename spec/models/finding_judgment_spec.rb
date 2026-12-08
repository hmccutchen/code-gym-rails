require "rails_helper"

RSpec.describe FindingJudgment do
  let(:criterion) { FindingCriterion.find("per_parent_association_query", version: 1) }
  let(:section) do
    { "scenario" => "A dispatcher lists outgoing parcels.", "question" => "How does this scale?",
      "snippet" => "parcels.map { |parcel| parcel.carrier.name }", "concept" => "n_plus_one",
      "answer_key" => { "issue" => "Private evidence.", "fix" => "Private correction." } }
  end
  let(:quote) { "parcel.carrier.name" }

  it "binds a grade to the exact final artifact across JSONB key reordering" do
    reordered = section.to_a.reverse.to_h.merge("answer_key" => section.fetch("answer_key").to_a.reverse.to_h)
    expect(described_class.digest(reordered)).to eq(described_class.digest(section))
    expect(described_class.digest(section.merge("question" => "Name the carrier."))).not_to eq(described_class.digest(section))
  end

  it "requires a unique public artifact anchor and excludes unsupported variants" do
    expect(described_class.anchored?(section, criterion, quote)).to be(true)
    expect(described_class.anchored?(section, criterion, "Private evidence.")).to be(false)
    expect(described_class.anchored?(section.merge("snippet" => "#{quote}\n#{quote}"), criterion, quote)).to be(false)
    expect(described_class.anchored?(section.merge("review_variant" => "pr_review"), criterion, quote)).to be(false)
  end

  it "judges from visible material without disclosing the intended criterion or original key" do
    request = SectionJudgePrompt.for_finding(ExerciseSection::CodeReview, section, rung: "mid_level", locked: false, prior_artifact: "customers.each(&:location)")
    expect(request.fetch(:prompt)).to include(quote, section.fetch("question"))
    expect(request.fetch(:prompt)).not_to include("Private evidence.", "n_plus_one")
    expect(request.fetch(:system)).to include("per_parent_association_query", "committing_partial_writes", "Pitched at: mid_level\n")
    expect(request.fetch(:system)).not_to include("locked:")
  end

  it "allows a different coding challenge to share the cited input-preservation requirement" do
    original = "Sort the numbers. Do not modify the input array."
    fresh = "Filter duplicate requests. Do not modify the input array."
    shared = "Do not modify the input array."
    source = Struct.new(:criterion, :criterion_version, :concept, :section_key, :artifact_quote)
      .new("mutating_caller_input", 1, "array_mutation_pitfalls", "challenge", shared)
    target = described_class.new(source, prior_section: { "question" => original })
    verdict = JudgeVerdict.new(status: :keep, finding_criterion: source.criterion, finding_quote: shared)

    expect(target.matches?({ "question" => fresh, "concept" => source.concept }, verdict)).to be(true)
    expect(target.matches?({ "question" => original, "concept" => source.concept }, verdict)).to be(false)
  end

  it "rejects identical Ruby even when the blind judge cites a different public span" do
    source = Struct.new(:criterion, :criterion_version, :concept, :section_key, :artifact_quote)
      .new(criterion.id, 1, criterion.concept, criterion.kind, "parcel.carrier")
    target = described_class.new(source, prior_section: section)
    verdict = JudgeVerdict.new(status: :keep, finding_criterion: criterion.id, finding_quote: "parcels.map")

    expect(target.matches?(section, verdict)).to be(false)
  end

  it "rejects a change only to the cited association on the same record" do
    source = Struct.new(:criterion, :criterion_version, :concept, :section_key, :artifact_quote)
      .new(criterion.id, 1, criterion.concept, criterion.kind, "parcel.carrier")
    target = described_class.new(source, prior_section: section)
    revised = section.merge("snippet" => section.fetch("snippet").sub("parcel.carrier", "parcel.vendor"))
    verdict = JudgeVerdict.new(status: :keep, finding_criterion: criterion.id, finding_quote: "parcel.vendor")

    expect(target.matches?(revised, verdict)).to be(false)
  end

  describe "fresh Ruby snippets about partial writes" do
    let(:prior_code) { "invoice.save! if balance == 1\ncharge.create!" }
    let(:original_quote) { "invoice.save!" }
    let(:source) do
      Struct.new(:criterion, :criterion_version, :concept, :section_key, :artifact_quote)
        .new("committing_partial_writes", 1, "transaction_safety", "code_review", original_quote)
    end
    let(:finding) { described_class.new(source, prior_section: { "snippet" => prior_code }) }

    def fresh?(snippet, quote)
      delivered = { "concept" => source.concept, "snippet" => snippet }
      result = JudgeVerdict.new(status: :keep, finding_criterion: source.criterion, finding_quote: quote)
      finding.matches?(delivered, result)
    end

    it "preserves the operation the learner must trace" do
      %w[destroy! create!].each do |operation|
        expect(fresh?(prior_code.sub("save!", operation), "invoice.#{operation}")).to be(true)
      end
    end

    it "preserves control flow and literal values" do
      [ prior_code.sub(" if ", " unless "), prior_code.sub("1", "2") ].each do |snippet|
        expect(fresh?(snippet, original_quote)).to be(true)
      end
    end

    context "when the snippet assigns a scalar and reads a parameter" do
      let(:prior_code) { "def apply(invoice, total)\n  due = total + 1\n  invoice.save! if due > 0\nend" }

      it "rejects formatting and renaming those local bindings" do
        renamed = prior_code.gsub("total", "amount").gsub("due", "pending").gsub(" + ", "+")
        expect(fresh?(renamed, original_quote)).to be(false)
      end
    end

    it "rejects renaming the records without changing the writes" do
      expect(fresh?(prior_code.gsub("invoice", "payment").gsub("charge", "receipt"), "payment.save!")).to be(false)
    end
  end

  it "refuses an invented quote, an edit, or an unsupported observation" do
    reply = { "status" => "keep", "criterion" => criterion.id, "artifact_quote" => quote }
    outcome = described_class.parse(reply, section)
    expect(outcome.finding_criterion).to eq(criterion.id)
    expect(outcome.finding_quote).to eq(quote)
    [ reply.merge("artifact_quote" => "not present"), reply.merge("status" => "edit"),
      reply.merge("criterion" => "new_finding"), reply.merge("extra" => true) ].each do |invalid|
      expect { described_class.parse(invalid, section) }.to raise_error(JudgeVerdict::Invalid)
    end
  end
end
