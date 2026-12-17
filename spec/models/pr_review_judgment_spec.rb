require "rails_helper"

RSpec.describe "PR Review blind judgment" do
  let(:kind) { ExerciseSection::CodeReview }
  let(:section) do
    {
      "review_variant" => "pr_review", "scenario" => "Show the booking service's availability.",
      "question" => "Explain the result and give your review disposition.",
      "requirements" => [ "When no slot is available, report the unavailable result." ],
      "file_1_path" => "app/services/availability.rb", "file_1_code" => "def available?\n  slots.any?\nend",
      "file_1_changed_lines" => [ 2 ],
      "file_2_path" => "app/controllers/bookings_controller.rb", "file_2_code" => "def status\n  available? ? :open : :unavailable\nend"
    }
  end
  let(:evidence) { [ { "path" => "app/services/availability.rb", "quote" => "slots.any?" } ] }
  let(:behavior) { { "requirement" => 1, "expected" => "true", "observed" => "true" } }
  let(:keep) do
    { "status" => "keep", "case" => "acceptable", "reason" => "The service tests whether a slot exists.",
      "evidence" => evidence, "behavior" => behavior }
  end

  def parse(payload, artifact: section)
    JudgeVerdict.parse(payload, kind: kind, section: artifact)
  end

  it "requests a case and grounded evidence without revealing the generator's case or hidden fields" do
    artifact = section.merge(
      "concept" => "CONCEPT_SENTINEL", "answer_key" => { "case" => "flawed", "reason" => "KEY_SENTINEL" },
      "target" => "TARGET_SENTINEL", "pitched_at" => "RUNG_SENTINEL", "source" => "SOURCE_SENTINEL",
      "answer_scaffold" => [ "SCAFFOLD_SENTINEL" ], "teaching_note" => "NOTE_SENTINEL", "extra" => "EXTRA_SENTINEL"
    )
    request = SectionJudgePrompt.generate(kind: kind, section: artifact, rung: "mid_level", locked: true)
    expect(request.fetch(:prompt)).to include(section.fetch("scenario"), section.fetch("question"), *section.fetch("requirements"),
      "File: app/services/availability.rb", "2 |   slots.any?", "File: app/controllers/bookings_controller.rb")
    expect(request.values.join).not_to match(/SENTINEL|review_variant|answer_key/)
    variants = request.fetch(:response_schema).fetch("anyOf")
    expect(variants.map { |variant| variant.fetch("required") }).to eq([
      %w[status case evidence reason behavior], %w[status case evidence reason behavior issues fields], %w[status principle evidence reason]
    ])
  end

  it "asks the judge to review as an engineer at the level the section is pitched at" do
    levels = { "junior" => "a junior", "mid_level" => "a mid-level", "senior" => "a senior", "principal_engineer" => "a principal" }
    expect(levels.keys).to eq(KindDifficulty::LEVELS)

    levels.each do |rung, reviewer|
      system = SectionJudgePrompt.generate(kind: kind, section: section, rung: rung, locked: false).fetch(:system)
      expect(system).to start_with("Independently review the public PR Review artifact as #{reviewer} Ruby/Rails engineer.")
    end
  end

  it "passes the public request through the existing section judge and parses its case" do
    service = FakeService.new("fake-key")
    allow(service).to receive(:call_and_log).and_return(text: keep.to_json)
    expect(service).to receive(:parse_json_object).with(keep.to_json, subject: "code_review verdict", log_raw: false, reply: kind_of(Hash)).and_call_original

    verdict = service.judge_section(User.new, kind, section, rung: "mid_level", locked: false)

    expect(verdict).to have_attributes(status: :keep, review_case: "acceptable", evidence: evidence, reason: keep.fetch("reason"))
  end

  it "rejects missing, ungrounded, duplicate or oversized evidence" do
    no_file = [ evidence.first.merge("path" => "app/services/another.rb") ]
    substring = [ evidence.first.merge("quote" => "slots") ]
    invented = [ evidence.first.merge("quote" => "slots.none?") ]
    unexpected = [ evidence.first.merge("line" => 2) ]
    [ nil, [], no_file, substring, invented, unexpected, evidence * 2, evidence * 3 ].each do |invalid|
      expect { parse(keep.merge("evidence" => invalid)) }.to raise_error(JudgeVerdict::Invalid)
    end

    ambiguous = section.merge("file_1_code" => "def available?\n  slots.any?\n  slots.any?\nend")
    expect { parse(keep, artifact: ambiguous) }.to raise_error(JudgeVerdict::Invalid)
  end

  it "requires a known disposition on keep or edit and accepts a closed rejection without one" do
    %w[unclear APPROVE].each do |invalid|
      expect { parse(keep.merge("case" => invalid)) }.to raise_error(JudgeVerdict::Invalid)
    end
    expect { parse(keep.except("case")) }.to raise_error(JudgeVerdict::Invalid)
    rejection = { "status" => "reject", "principle" => "underdetermined", "evidence" => "The shown caller omits its output.",
                  "reason" => "Two plausible outcomes would change the review disposition." }
    expect(parse(rejection)).to have_attributes(status: :reject, principle: "underdetermined", review_case: nil)
    expect { parse(rejection.merge("case" => "acceptable")) }.to raise_error(JudgeVerdict::Invalid)
    expect { parse(rejection.merge("principle" => "material_blocker")) }.to raise_error(JudgeVerdict::Invalid)
  end

  it "requires a behavior observation of the right shape naming a visible requirement" do
    [ nil, behavior.merge("extra" => "x"), behavior.merge("requirement" => 0), behavior.merge("requirement" => 2),
      behavior.merge("requirement" => "1"), behavior.merge("expected" => " ") ].each do |bad_behavior|
      expect { parse(keep.merge("behavior" => bad_behavior)) }.to raise_error(JudgeVerdict::Invalid)
    end
  end

  it "accepts a judge's results whatever their wording, leaving the case rule to the key" do
    reworded = behavior.merge("expected" => "1 query for 50 events", "observed" => "1 query, nil memoized")

    expect(parse(keep.merge("behavior" => reworded))).to have_attributes(status: :keep, review_case: "acceptable", behavior: reworded)
    expect(parse(keep.merge("case" => "flawed"))).to have_attributes(review_case: "flawed", behavior: behavior)
  end

  describe "agreement with the key" do
    let(:keyed) do
      section.merge("requirements" => [ *section.fetch("requirements"), "Report an open slot as open." ],
        "file_2_code" => "def status\n  available? ? :unavailable : :open\nend",
        "answer_key" => { "case" => "flawed", "reason" => "KEY_REASON_SENTINEL", "evidence" => evidence,
                          "behavior" => { "requirement" => 2, "expected" => ":open", "observed" => ":unavailable" } })
    end
    let(:blind) do
      keep.merge("case" => "flawed", "behavior" => { "requirement" => 2, "expected" => "status :open", "observed" => "returns :unavailable" })
    end

    let(:acceptable_keyed) do
      section.merge("answer_key" => { "case" => "acceptable", "reason" => "KEY_REASON_SENTINEL", "evidence" => evidence,
                                       "behavior" => behavior })
    end

    it "agrees on the case alone for an acceptable change, and also on the requirement and an evidence line for a flawed one" do
      reworded = { "requirement" => 1, "expected" => "returns true", "observed" => "returns true" }
      differing = { "requirement" => 1, "expected" => "1 query for 50 events", "observed" => "1 query, nil memoized" }
      two_requirements = acceptable_keyed.merge("requirements" => keyed.fetch("requirements"))
      other_line = [ { "path" => "app/controllers/bookings_controller.rb", "quote" => "available? ? :unavailable : :open" } ]
      identical = blind.merge("behavior" => { "requirement" => 2, "expected" => ":unavailable", "observed" => ":unavailable" })
      quote_gone = keyed.merge("file_1_code" => "def available?\n  slots.present?\nend",
        "answer_key" => keyed.fetch("answer_key").merge("evidence" => other_line))
      rows = [
        [ "acceptable, results reworded", acceptable_keyed, keep.merge("behavior" => reworded), true ],
        [ "acceptable, results worded differently", acceptable_keyed, keep.merge("behavior" => differing), true ],
        [ "acceptable, different requirement", two_requirements, keep.merge("behavior" => behavior.merge("requirement" => 2)), true ],
        [ "flawed, results reworded", keyed, blind, true ],
        [ "flawed, identical results", keyed, identical, true ],
        [ "flawed, quoted line gone from the matched artifact", quote_gone, blind, false, keyed ],
        [ "flawed, different requirement", keyed, blind.merge("behavior" => blind.fetch("behavior").merge("requirement" => 1)), false ],
        [ "flawed, different evidence line", keyed, blind.merge("evidence" => other_line), false ],
        [ "different case", keyed, keep.merge("behavior" => behavior.merge("expected" => ":open", "observed" => ":open")), false ]
      ]

      rows.each do |label, artifact, payload, agrees, parsed_against = artifact|
        verdict = parse(payload, artifact: parsed_against)
        expect(ExerciseSection::CodeReview::PrReview::Judgment.matches_key?(artifact, verdict)).to be(agrees), label
      end
    end
  end

  it "names the failed check, and no key or reply text, when an assessment is invalid" do
    artifact = section.merge("answer_key" => { "reason" => "KEY_REASON_SENTINEL" })
    checks = {
      "evidence_quote_unresolved" => keep.merge("evidence" => [ evidence.first.merge("quote" => "REPLY_QUOTE_SENTINEL") ]),
      "behavior_fields_wrong" => keep.merge("behavior" => behavior.merge("extra" => "REPLY_FIELD_SENTINEL")),
      "behavior_requirement_invalid" => keep.merge("behavior" => behavior.merge("requirement" => 2)),
      "behavior_outcome_unusable" => keep.merge("behavior" => behavior.merge("expected" => "REPLY_RESULT_SENTINEL" * 5)),
      "case_mismatch" => keep.merge("case" => "REPLY_CASE_SENTINEL")
    }

    checks.each do |failure, payload|
      expect { parse(payload, artifact: artifact) }.to raise_error(JudgeVerdict::Invalid) { |error|
        expect(error.message).to eq("invalid or ungrounded PR Review assessment (#{failure})")
        expect(ExerciseSection::CodeReview::PrReview::FAILURES.values.flatten).to include(failure)
      }
    end
  end

  it "allows bounded scenario and question edits while refusing changes to requirements, code, or keys" do
    edit = keep.merge("status" => "edit", "case" => "flawed", "behavior" => behavior.merge("observed" => "false"), "issues" => [
      { "type" => "leakage", "evidence" => "The question hinted at a line." }
    ], "fields" => { "scenario" => "Describe how booking availability is reported." })

    expect(parse(edit)).to have_attributes(status: :edit, review_case: "flawed", fields: edit.fetch("fields"))
    [ "requirements", "file_1_code", "answer_key" ].each do |field|
      expect { parse(edit.merge("fields" => { field => "replacement" })) }.to raise_error(JudgeVerdict::Invalid)
    end
    expect { parse(edit.merge("fields" => { "question" => "x" * 301 })) }.to raise_error(JudgeVerdict::Invalid)
    expect { parse(edit.merge("fields" => { "scenario" => "Two\nlines" })) }.to raise_error(JudgeVerdict::Invalid)
  end
end
