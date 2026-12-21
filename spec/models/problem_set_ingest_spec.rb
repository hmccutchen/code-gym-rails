require "rails_helper"

# No test outside this file may touch a step; callers and their specs assert through .call.
RSpec.describe ProblemSetIngest do
  # The steps are ordered and none undoes another, so one field after a full run tests that step.
  def step(problem_set, language: "ruby_rails")
    described_class.call(problem_set, language: language, daily: DailyKinds::DEFAULT, expected_keys: problem_set.keys).problem_set
  rescue ProviderError::InvalidResponseError
    raise
  end

  def ingest(problem_set, language: "ruby_rails")
    described_class.call(problem_set, language: language, daily: DailyKinds::DEFAULT, expected_keys: problem_set.keys)
  end

  describe "key notes" do
    let(:code_review) do
      { "concept" => "n_plus_one", "snippet" => "orders.each do |order|\n  order.customer.name\nend",
        "answer_key" => { "issue" => "`order.customer.name` per row", "why_it_matters" => "one query each", "fix" => "Preload." } }
    end
    let(:plan_review) do
      { "concept" => "scope_creep", "plan_excerpt" => "Cache it for exactly 300 seconds.",
        "answer_key" => { "flaws" => [ { "flaw" => "`exactly 300 seconds` has no reason", "pushback" => "Why 300?" },
                                       { "flaw" => "`an admin endpoint` grew the scope", "pushback" => "Split it." } ] } }
    end

    def notes(problem_set, language: "ruby_rails") = ingest(problem_set, language: language).key_notes.map { |note| note.to_h.except(:quotes) }

    it "notes each keyed section once, with its language and outcome" do
      expect(notes({ "code_review" => code_review })).to eq([ { key: "code_review", language: "ruby_rails", outcome: "ok" } ])
    end

    it "notes a dropped key or one the provider never sent as missing, and keeps the section" do
      result = ingest({ "code_review" => code_review.merge("answer_key" => { "issue" => " " }),
                        "security_review" => { "concept" => "sql_injection_prevention", "snippet" => "User.find(id)" } })

      expect(result.key_notes.map { |note| note.to_h.except(:quotes) }).to contain_exactly(
        { key: "code_review", language: "ruby_rails", outcome: "missing" },
        { key: "security_review", language: "ruby_rails", outcome: "missing" }
      )
      expect(result.problem_set.keys).to include("code_review", "security_review")
      expect(result.problem_set["code_review"]).not_to have_key("answer_key")
    end

    it "drops a whole key with a field past PlantedKey::MAX_LENGTH, keeps the section, and notes it as too_long" do
      long = "`order.customer.name` #{'x' * PlantedKey::MAX_LENGTH}"
      result = ingest({ "code_review" => code_review.merge("answer_key" => code_review["answer_key"].merge("fix" => long)) })

      expect(result.key_notes.map { |note| note.to_h.except(:quotes) }).to eq([ { key: "code_review", language: "ruby_rails", outcome: "too_long" } ])
      expect(result.problem_set["code_review"]).not_to have_key("answer_key")
      expect(result.problem_set["code_review"]["snippet"]).to eq(code_review["snippet"])
    end

    it "drops a list key whose one entry runs past the limit, rather than the entry alone" do
      flaws = plan_review["answer_key"]["flaws"] + [ { "flaw" => "`exactly 300 seconds` #{'x' * PlantedKey::MAX_LENGTH}", "pushback" => "p" } ]
      result = ingest({ "plan_review" => plan_review.merge("answer_key" => { "flaws" => flaws }) })

      expect(result.key_notes.map(&:outcome)).to eq([ "too_long" ])
      expect(result.problem_set["plan_review"]).not_to have_key("answer_key")
    end

    it "notes a key quoting text the plan doesn't contain as quote_missing, and keeps the key" do
      result = ingest({ "plan_review" => plan_review })

      expect(result.key_notes.map(&:outcome)).to eq([ "quote_missing" ])
      expect(result.problem_set["plan_review"]["answer_key"]["flaws"].size).to eq(2)
    end

    it "checks quotes against the code as formatted, so a key quoting the reformatted code still matches" do
      allow(CodeFormat).to receive(:all) { |snippets, **| snippets.map { |code| code.tr("'", '"') } }
      section = code_review.merge("snippet" => "name = 'x'", "answer_key" => code_review["answer_key"].merge("issue" => '`name = "x"` is read in a loop'))

      expect(notes({ "code_review" => section }).map { |note| note[:outcome] }).to eq([ "ok" ])
    end

    it "notes only the section that won its slot, but cleans a losing alternative's key, since a judged day can still ship it" do
      security = { "concept" => "sql_injection_prevention", "snippet" => "User.find(id)", "answer_key" => "not a key" }
      result = ingest({ "code_review" => code_review, "architecture" => { "concept" => "service_boundaries", "question" => "q" },
                        "security_review" => security })

      expect(result.key_notes.map(&:key)).to eq([ "code_review" ])
      expect(result.problem_set["security_review"]).not_to have_key("answer_key")
    end

    it "drops a losing alternative's too-long key as well, with no note, since only winners are noted" do
      long_key = %w[vulnerability exploit mitigation].index_with { |field| "`User.find(id)` #{field}" }
                                                       .merge("mitigation" => "x" * (PlantedKey::MAX_LENGTH + 1))
      security = { "concept" => "sql_injection_prevention", "snippet" => "User.find(id)", "answer_key" => long_key }
      result = ingest({ "code_review" => code_review, "architecture" => { "concept" => "service_boundaries", "question" => "q" },
                        "security_review" => security })

      expect(result.key_notes.map { |note| note.to_h.except(:quotes) }).to eq([ { key: "code_review", language: "ruby_rails", outcome: "ok" } ])
      expect(result.problem_set["security_review"]).not_to have_key("answer_key")
    end

    it "matches a key quoting the provider's own Ruby against the code the real formatter re-spaced" do
      allow(CodeFormat).to receive(:all).and_call_original
      section = code_review.merge("snippet" => "def total\n  {a: 1}.sum { |k,v| v+1 }\nend",
                                  "answer_key" => code_review["answer_key"].merge("issue" => "`{a: 1}.sum { |k,v| v+1 }` sums one pair"))

      expect(ingest({ "code_review" => section }).problem_set["code_review"]["snippet"]).to include("{ a: 1 }")
      expect(notes({ "code_review" => section }).map { |note| note[:outcome] }).to eq([ "ok" ])
    end

    it "checks a migration day's key against the schema the server stamped, not the provider's" do
      migration = instance_double(RealSource::Migration, scenario: "s", id: "db/migrate/1_add_owner.rb",
                                                         current_schema: %(create_table "things" do |t|\n  t.bigint "owner_id"\nend\n))
      section = code_review.merge("current_schema" => "invented", "snippet" => "add_column :things, :owner_id, :bigint",
                                  "answer_key" => code_review["answer_key"].merge("issue" => '`t.bigint "owner_id"` has no index'))

      result = described_class.call({ "code_review" => section }, language: "ruby_rails", daily: DailyKinds::DEFAULT,
                                    expected_keys: [ "code_review" ], code_review_source: migration)

      expect(result.key_notes.map(&:outcome)).to eq([ "ok" ])
    end

    it "notes no section whose kind plants no key" do
      expect(notes({ "pattern" => { "concept" => "service_objects", "question" => "q" } })).to eq([])
    end
  end

  describe "grounding a code_review in real source" do
    let(:excerpt) { RealSource::APPLICATION_CODE.first }

    def grounded(problem_set, source:)
      described_class.call(problem_set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: problem_set.keys,
                           code_review_source: source).problem_set
    end

    it "stamps the server's scenario over whatever the provider wrote" do
      set = grounded({ "code_review" => { "snippet" => "x = 1", "concept" => "memoization", "scenario" => "inventory restocking service" } },
                     source: excerpt)

      expect(set["code_review"]["scenario"]).to eq(excerpt.scenario)
    end

    it "leaves the trace the next pick reads" do
      set = grounded({ "code_review" => { "snippet" => "x = 1", "concept" => "memoization" } }, source: excerpt)

      expect(set["code_review"]["source"]).to eq(excerpt.id)
    end

    it "leaves the provider's scenario alone on a toy day" do
      set = grounded({ "code_review" => { "snippet" => "x = 1", "concept" => "memoization", "scenario" => "inventory restocking service" } },
                     source: nil)

      expect(set["code_review"]["scenario"]).to eq("inventory restocking service")
      expect(set["code_review"]).not_to have_key("source")
    end

    it "strips a provider-supplied source on a toy day, so a set that never showed an excerpt cannot mark it seen" do
      set = grounded({ "code_review" => { "snippet" => "x = 1", "concept" => "memoization", "source" => excerpt.id } }, source: nil)

      expect(set["code_review"]).not_to have_key("source")
    end

    describe "the current schema" do
      # A double, since a real Migration reads db/schema.rb and this file stays disk-free.
      let(:migration) do
        instance_double(RealSource::Migration, scenario: "Modelled on Code Gym's own migration",
                                               id: "db/migrate/1_create_things.rb",
                                               current_schema: %(create_table "things" do |t|\nend\n))
      end

      it "stamps the server's own on a grounded migration day" do
        set = grounded({ "code_review" => { "snippet" => "x = 1", "concept" => "wrong_cardinality", "current_schema" => "invented" } },
                       source: migration)

        expect(set["code_review"]["current_schema"]).to eq(migration.current_schema)
      end

      it "strips a provider-supplied one on a toy day" do
        set = grounded({ "code_review" => { "snippet" => "x = 1", "concept" => "memoization", "current_schema" => "invented" } }, source: nil)

        expect(set["code_review"]).not_to have_key("current_schema")
      end

      it "strips a provider-supplied one on a method day, which has no table" do
        set = grounded({ "code_review" => { "snippet" => "x = 1", "concept" => "memoization", "current_schema" => "invented" } },
                       source: excerpt)

        expect(set["code_review"]).not_to have_key("current_schema")
      end

      it "strips a provider-supplied one from every other section, leaving the stamp alone" do
        set = grounded({ "code_review" => { "snippet" => "x = 1", "concept" => "wrong_cardinality" },
                         "pattern" => { "concept" => "memoization", "current_schema" => "invented" } },
                       source: migration)

        expect(set["pattern"]).not_to have_key("current_schema")
        expect(set["code_review"]["current_schema"]).to eq(migration.current_schema)
      end
    end
  end

  describe ".call" do
    it "returns the cleaned problem set and the concepts it could not place" do
      result = ingest({ "code_review" => { "snippet" => "x = 1", "concept" => "not_a_real_concept" } })

      expect(result.problem_set["code_review"]["concept"]).to eq("other")
      expect(result.suggested_concepts.map(&:name)).to eq([ "not_a_real_concept" ])
      expect(result.suggested_concepts.map(&:bucket)).to eq([ "ruby_rails" ])
    end

    it "reports no suggestions when every concept is on its vocabulary" do
      result = ingest({ "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" } })

      expect(result.suggested_concepts).to be_empty
    end

    it "reports nothing at all when the set is rejected" do
      set = { "ambiguity_hunt" => { "concept" => "invented_concept", "planted_ambiguities" => [] } }

      expect { ingest(set) }.to raise_error(ProviderError::UnusableSectionError, /No usable section left/)
    end

    describe "a section its kind refuses" do
      it "leaves only that section out and reports it with its concept and the check's reason" do
        hunt = { "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" },
                 "ambiguity_hunt" => { "concept" => "missing_success_criteria", "planted_ambiguities" => [] } }
        result = ingest(hunt)

        expect(result.problem_set.keys).to eq([ "code_review" ])
        expect(result.unusable_sections).to eq([
          described_class::Unusable.new(key: "ambiguity_hunt", concept: "missing_success_criteria",
                                        reason: "Ambiguity hunt returned no usable planted_ambiguities to grade coverage against",
                                        code: "ambiguity_hunt.planted_ambiguities_missing")
        ])
      end

      it "checks the lower-precedence shape that takes a refused section's slot" do
        pseudo = { "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" },
                   "ambiguity_hunt" => { "concept" => "missing_success_criteria", "planted_ambiguities" => [] },
                   "pseudocode_to_code" => { "concept" => "x", "problem_statement" => " " } }
        result = ingest(pseudo)

        expect(result.problem_set.keys).to eq([ "code_review" ])
        expect(result.unusable_sections.map(&:key)).to eq(%w[ambiguity_hunt pseudocode_to_code])
      end

      it "keeps a requested, usable lower-precedence shape when an unrequested one above it is refused" do
        pseudo = { "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" },
                   "ambiguity_hunt" => { "concept" => "missing_success_criteria", "planted_ambiguities" => [] },
                   "pseudocode_to_code" => { "concept" => "x", "problem_statement" => "Write the function" } }
        result = described_class.call(pseudo, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pseudocode_to_code])

        expect(result.problem_set.keys).to contain_exactly("code_review", "pseudocode_to_code")
        expect(result.unusable_sections.map(&:key)).to eq([ "ambiguity_hunt" ])
      end

      it "reports no concept when the refused section's tag is off its vocabulary" do
        result = ingest({ "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" },
                          "pseudocode_to_code" => { "concept" => "invented", "problem_statement" => "" } })

        expect(result.unusable_sections.sole.concept).to be_nil
      end

      it "still refuses a set missing a requested key entirely" do
        expect { described_class.call({ "code_review" => {} }, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern]) }
          .to raise_error(ProviderError::InvalidResponseError, /omitted/)
      end

      it "reports nothing for a set with nothing to refuse" do
        expect(ingest({ "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" } }).unusable_sections).to eq([])
      end
    end

    it "writes no SuggestedConcept rows of its own" do
      expect { ingest({ "code_review" => { "snippet" => "x = 1", "concept" => "invented_concept" } }) }
        .not_to change(SuggestedConcept, :count)
    end
  end

  # Generation declines to ask for this, but an arriving tag is real; rewriting it would destroy history.
  it "keeps a data-modeling concept tagged on parsons_problem" do
    result = ingest({ "parsons_problem" => { "concept" => "missing_index", "blocks" => %w[a b c d e] } })

    expect(result.problem_set["parsons_problem"]["concept"]).to eq("missing_index")
    expect(result.suggested_concepts).to be_empty
  end

  describe ".prune_to_expected_keys" do
    it "returns a deep-duped set containing only the expected keys" do
      drafted = {
        "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" },
        "parsons_problem" => {
          "concept" => "memoization",
          "blocks" => [ "one", "two", "three", "four" ],
          "display_order" => [ 1, 3, 2, 0 ]
        },
        "architecture" => { "concept" => "sync_vs_async" }
      }

      pruned = described_class.prune_to_expected_keys(drafted, expected_keys: %w[code_review parsons_problem])
      pruned["parsons_problem"]["display_order"] << 4

      expect(pruned.keys).to contain_exactly("code_review", "parsons_problem")
      expect(drafted.keys).to contain_exactly("code_review", "parsons_problem", "architecture")
      expect(drafted.dig("parsons_problem", "display_order")).to eq([ 1, 3, 2, 0 ])
    end
  end

  describe "parsons block scrambling" do
    it "persists a display order that is a permutation of the blocks" do
      set = step({ "parsons_problem" => { "blocks" => %w[a b c d e] } })

      expect(set["parsons_problem"]["display_order"].sort).to eq([ 0, 1, 2, 3, 4 ])
    end

    it "never ships the already-solved arrangement" do
      20.times do
        set = step({ "parsons_problem" => { "blocks" => %w[a b c d e] } })
        expect(set["parsons_problem"]["display_order"]).not_to eq([ 0, 1, 2, 3, 4 ])
      end
    end

    it "shuffles the fewest and the most blocks the contract allows" do
      [ 5, 8 ].each do |count|
        set = step({ "parsons_problem" => { "blocks" => Array.new(count) { |i| "block #{i}" } } })

        expect(set["parsons_problem"]["display_order"]).to match_array((0...count).to_a)
        expect(set["parsons_problem"]["display_order"]).not_to eq((0...count).to_a)
      end
    end

    it "leaves a parsons alternate that loses the third slot unarranged" do
      set = step({ "architecture" => { "question" => "q" },
                  "parsons_problem" => { "blocks" => %w[a b c d e] } })

      expect(ExerciseSection.resolved_keys(set, daily: DailyKinds::DEFAULT)).not_to include("parsons_problem")
      expect(set["parsons_problem"]).not_to have_key("display_order")
    end
  end

    describe "the answer key"  do
      def planted(*entries)
        { "ambiguity_hunt" => { "request" => "vague", "planted_ambiguities" => entries.flatten(1) } }
      end

      def exactly_enough
        Array.new(ExerciseSection::AmbiguityHunt::PLANTED_COUNT) { |i| "ambiguity #{i}" }
      end

      it "passes a list of exactly the planted count through" do
        set = planted(exactly_enough)
        result = step(set)
        expect(result["ambiguity_hunt"]["planted_ambiguities"]).to eq(exactly_enough)
      end

      it "strips whitespace off each entry" do
        set = planted(exactly_enough.map { |a| "  #{a}\n" })
        step(set)
        expect(set["ambiguity_hunt"]["planted_ambiguities"]).to eq(exactly_enough)
      end

      def refusal_of(hunt)
        ingest({ "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" } }.merge(hunt)).unusable_sections.map(&:reason)
      end

      it "leaves the hunt out when the field is missing entirely" do
        expect(refusal_of({ "ambiguity_hunt" => { "request" => "vague" } })).to contain_exactly(/no usable planted_ambiguities/)
      end

      it "leaves the hunt out when the field is not an array" do
        expect(refusal_of({ "ambiguity_hunt" => { "planted_ambiguities" => "one; two; three; four" } }))
          .to contain_exactly(/no usable planted_ambiguities/)
      end

      it "leaves the hunt out when every entry is unusable" do
        expect(refusal_of(planted([ "   ", nil, 42, "" ]))).to contain_exactly(/no usable planted_ambiguities/)
      end

      it "keeps a gradable list that came back short of the asked-for count" do
        set = planted(exactly_enough.first(2) + [ "  ", nil ])
        step(set)
        expect(set["ambiguity_hunt"]["planted_ambiguities"]).to eq(exactly_enough.first(2))
      end

      it "keeps a list that came back over the asked-for count, up to the ingest bound" do
        set = planted(exactly_enough + [ "one more" ])
        step(set)
        expect(set["ambiguity_hunt"]["planted_ambiguities"]).to eq(exactly_enough + [ "one more" ])
      end

      it "truncates a runaway list at AmbiguityHunt::MAX_PLANTED" do
        set = planted(Array.new(40) { |i| "ambiguity #{i}" })
        step(set)
        expect(set["ambiguity_hunt"]["planted_ambiguities"].size).to eq(ExerciseSection::AmbiguityHunt::MAX_PLANTED)
      end

      it "does nothing for a problem set with no ambiguity_hunt section" do
        set = { "plan_review" => { "plan_excerpt" => "a plan" } }
        expect { step(set) }.not_to raise_error
      end

      it "ignores an unusable list on an ambiguity_hunt that lost the fourth slot to plan_review" do
        set = {
          "plan_review"    => { "plan_excerpt" => "a plan" },
          "ambiguity_hunt" => { "request" => "vague" }
        }

        expect { step(set) }.not_to raise_error
      end
    end

    describe "the pseudocode problem statement" do
      def pseudocode(statement)
        { "pseudocode_to_code" => { "title" => "P2C", "problem_statement" => statement } }
      end

      it "strips the statement" do
        expect(step(pseudocode("  merge ranges \n"))["pseudocode_to_code"]["problem_statement"]).to eq("merge ranges")
      end

      it "truncates a runaway statement at PseudocodeToCode::MAX_PROBLEM_STATEMENT_LENGTH" do
        statement = step(pseudocode("x" * 5_000))["pseudocode_to_code"]["problem_statement"]

        expect(statement.length).to eq(ExerciseSection::PseudocodeToCode::MAX_PROBLEM_STATEMENT_LENGTH)
      end

      it "leaves the section out when the statement is blank or not a string" do
        [ nil, "   ", 42, [ "merge ranges" ] ].each do |statement|
          result = ingest({ "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" } }.merge(pseudocode(statement)))

          expect(result.problem_set).not_to have_key("pseudocode_to_code")
          expect(result.unusable_sections.map(&:reason)).to contain_exactly(/no usable problem_statement/)
        end
      end

      it "ignores an unusable statement on a section that lost the fourth slot" do
        set = pseudocode(nil).merge("ambiguity_hunt" => { "planted_ambiguities" => [ "who can see it?" ] })

        expect { step(set) }.not_to raise_error
      end
    end

    describe "each kind's own boundary check" do
      it "runs only for the sections the set resolves to" do
        allow(ExerciseSection::PlanReview).to receive(:reject_unusable!)
        allow(ExerciseSection::AmbiguityHunt).to receive(:reject_unusable!)
        allow(ExerciseSection::Architecture).to receive(:reject_unusable!)
        allow(ExerciseSection::Challenge).to receive(:reject_unusable!)
        set = {
          "code_review"    => { "concept" => "n_plus_one" },
          "architecture"   => { "question" => "which?" },
          "challenge"      => { "question" => "unrendered alternate" },
          "plan_review"    => { "plan_excerpt" => "a plan" },
          "ambiguity_hunt" => { "request" => "vague" }
        }

        step(set)

        expect(ExerciseSection::Architecture).to have_received(:reject_unusable!)
          .with(set["architecture"], language: "ruby_rails", file_range: 1..1, mode: nil, support_mode: nil)
        expect(ExerciseSection::PlanReview).to have_received(:reject_unusable!)
          .with(set["plan_review"], language: "ruby_rails", file_range: 1..1, mode: nil, support_mode: nil)
        expect(ExerciseSection::Challenge).not_to have_received(:reject_unusable!)
        expect(ExerciseSection::AmbiguityHunt).not_to have_received(:reject_unusable!)
      end
    end

    describe "concepts" do
      it "keeps on-list concepts and maps off-list ones to 'other'" do
        set = {
          "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" },
          "pattern" => { "concept" => "N+1 Queries!!" },
          "challenge" => { "question" => "no concept key" }
        }
        out = step(set)
        expect(out["code_review"]["concept"]).to eq("n_plus_one")
        expect(out["pattern"]["concept"]).to eq("other")
        expect(out["challenge"]).not_to have_key("concept")
      end

      it "validates against the JS vocabulary when language is javascript" do
        set = {
          "code_review" => { "snippet" => "x = 1", "concept" => "closures" },
          "pattern" => { "concept" => "n_plus_one" }
        }
        out = step(set, language: "javascript")
        expect(out["code_review"]["concept"]).to eq("closures")
        expect(out["pattern"]["concept"]).to eq("other")
      end

      it "reports an off-list concept as a suggestion in the day's bucket" do
        result = ingest({ "pattern" => { "concept" => "N+1 Queries!!" } })

        expect(result.suggested_concepts.size).to eq(1)
        expect(result.suggested_concepts.first.bucket).to eq("ruby_rails")
        expect(result.suggested_concepts.first.name).to eq("N+1 Queries!!")
      end

      it "reports no suggestion for an on-list concept" do
        expect(ingest({ "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" } }).suggested_concepts).to be_empty
      end

      it "reports no suggestion for a section with no concept key" do
        expect(ingest({ "challenge" => { "question" => "no concept key" } }).suggested_concepts).to be_empty
      end

      it "validates the architecture section against ARCHITECTURE_CONCEPTS regardless of language" do
        set = {
          "code_review"  => { "snippet" => "x = 1", "concept" => "n_plus_one" },
          "architecture" => { "concept" => "service_boundaries" }
        }
        out = step(set, language: "javascript")
        expect(out["architecture"]["concept"]).to eq("service_boundaries")
        expect(out["code_review"]["concept"]).to eq("other")
      end

      it "maps an off-list architecture concept to 'other' and reports it under the 'architecture' bucket" do
        set = { "architecture" => { "concept" => "Microservices Everywhere!!" } }

        result = ingest(set, language: "ruby_rails")

        expect(result.problem_set["architecture"]["concept"]).to eq("other")
        expect(result.suggested_concepts.map(&:bucket)).to eq([ "architecture" ])
      end

      it "does not treat a Rails concept as valid in the architecture section" do
        set = { "architecture" => { "concept" => "n_plus_one" } }
        out = step(set, language: "ruby_rails")
        expect(out["architecture"]["concept"]).to eq("other")
      end

      it "validates the security_review section against that language's security_concepts, not the full vocabulary" do
        set = {
          "code_review"     => { "snippet" => "x = 1", "concept" => "memoization" },
          "security_review" => { "snippet" => "x = 1", "concept" => "sql_injection_prevention" }
        }
        out = step(set, language: "ruby_rails")
        expect(out["code_review"]["concept"]).to eq("memoization")
        expect(out["security_review"]["concept"]).to eq("sql_injection_prevention")
      end

      it "maps an on-language-vocabulary but off-security-list concept in security_review to 'other'" do
        set = { "security_review" => { "snippet" => "x = 1", "concept" => "memoization" } }
        result = ingest(set, language: "ruby_rails")

        expect(result.problem_set["security_review"]["concept"]).to eq("other")
        expect(result.suggested_concepts.map(&:bucket)).to eq([ "ruby_rails" ])
      end
    end

    describe "concepts in the fourth-slot vocabularies" do
      it "keeps a valid plan_review concept and buckets suggestions under plan_review" do
        set = { "plan_review" => { "concept" => "scope_creep" } }
        result = step(set, language: "ruby_rails")
        expect(result["plan_review"]["concept"]).to eq("scope_creep")
      end

      it "normalizes an off-vocabulary plan_review concept to other" do
        set = { "plan_review" => { "concept" => "n_plus_one" } }
        result = step(set, language: "ruby_rails")
        expect(result["plan_review"]["concept"]).to eq("other")
      end

      it "keeps a valid ambiguity_hunt concept regardless of the day's language" do
        set = { "ambiguity_hunt" => { "concept" => "missing_success_criteria",
                                      "planted_ambiguities" => [ "a gap" ] } }
        result = step(set, language: "javascript")
        expect(result["ambiguity_hunt"]["concept"]).to eq("missing_success_criteria")
      end
    end

    describe "teaching notes" do
      let(:limit) { ExerciseSection::MAX_TEACHING_NOTE_LENGTH }

      it "keeps a note at the length limit" do
        set = { "pattern" => { "question" => "q", "teaching_note" => "x" * limit } }

        expect(step(set)["pattern"]["teaching_note"].length).to eq(limit)
      end

      it "drops a note past the length limit, since a runaway reply is not a hint" do
        set = { "pattern" => { "question" => "q", "teaching_note" => "Done. . . . End. " * limit } }

        expect(step(set)["pattern"]).not_to have_key("teaching_note")
      end

      def dropped_note_warnings(set, expected_keys: set.keys)
        warnings = []
        allow(Rails.logger).to receive(:warn) { |message| warnings << message }
        result = described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: expected_keys)
        [ result.problem_set, warnings.grep(/\[teaching_note_dropped\]/) ]
      end

      [ [ "a list" ], { "a" => "hash" }, 42, nil ].each do |note|
        it "drops a #{note.class} note, since it is not text, and logs the reason without a length" do
          problem_set, warnings = dropped_note_warnings({ "pattern" => { "question" => "q", "teaching_note" => note } })

          expect(problem_set["pattern"]).not_to have_key("teaching_note")
          expect(warnings.size).to eq(1)
          expect(warnings.first).to include("not_text")
          expect(warnings.first).not_to match(/\d/)
        end
      end

      it "logs the length of a note dropped for running long" do
        _, warnings = dropped_note_warnings({ "pattern" => { "question" => "q", "teaching_note" => "x" * (limit + 1) } })

        expect(warnings).to contain_exactly(a_string_including("too_long", (limit + 1).to_s))
      end

      it "logs a provider-chosen section key without a raw newline" do
        set = { "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" }, "pattern" => { "concept" => "memoization" },
                "odd\nkey" => { "question" => "q", "teaching_note" => [ "a list" ] } }

        problem_set, warnings = dropped_note_warnings(set, expected_keys: %w[code_review pattern])

        expect(problem_set).to have_key("odd\nkey")
        expect(warnings.size).to eq(1)
        expect(warnings.first).to include('"odd\\nkey"')
        expect(warnings.first).not_to include("\n")
      end
    end

    describe "answer scaffolds" do
      it "keeps a usable scaffold on a scaffolded section" do
        set = { "pattern" => { "answer_scaffold" => [ "  Your approach:  ", "What breaks:" ] } }

        expect(step(set)["pattern"]["answer_scaffold"])
          .to eq([ "Your approach:", "What breaks:" ])
      end

      it "bounds a scaffold the model let run long or wide" do
        set = { "architecture" => { "answer_scaffold" => (1..9).map { |i| "L#{i}: " + "x" * 200 } } }

        labels = step(set)["architecture"]["answer_scaffold"]
        expect(labels.size).to eq(ExerciseSection::MAX_SCAFFOLD_LABELS)
        expect(labels.map(&:length)).to all(be <= ExerciseSection::MAX_SCAFFOLD_LABEL_LENGTH)
      end

      it "drops an unusable scaffold instead of persisting it" do
        [ "not an array", [], [ "", nil ], [ 42, true ], 42 ].each do |bad|
          set = { "pattern" => { "question" => "q", "answer_scaffold" => bad } }
          expect(step(set)["pattern"]).not_to have_key("answer_scaffold")
        end
      end

      it "strips a scaffold the model volunteered for an unscaffolded section" do
        set = { "code_review" => { "snippet" => "x = 1", "answer_scaffold" => [ "Nope:" ] } }

        expect(step(set)["code_review"]).not_to have_key("answer_scaffold")
      end

      it "leaves a section that carries no scaffold alone" do
        set = { "pattern" => { "question" => "q" } }

        expect(step(set)).to eq("pattern" => { "question" => "q" })
      end
    end

    describe "diagrams" do
      it "keeps a usable diagram on a diagrammable section" do
        set = { "code_review" => { "snippet" => "x = 1", "diagram" => "  flowchart TD\n  A[Job] --> B[(DB)]  " } }

        expect(step(set)["code_review"]["diagram"])
          .to eq("flowchart TD\n  A[Job] --> B[(DB)]")
      end

      it "drops an unusable diagram instead of persisting it" do
        [ "", "   ", nil, 42, [ "flowchart TD" ], "flowchart TD\n#{'x' * MermaidSource::MAX_LENGTH}",
          "sequenceDiagram\n  A->>B: hi", "flowchart TD\n  A --> B\n  classDef hot fill:#f00" ].each do |bad|
          set = { "pattern" => { "question" => "q", "diagram" => bad } }
          expect(step(set)["pattern"]).not_to have_key("diagram")
        end
      end

      it "strips a diagram the model volunteered for a non-diagrammable section" do
        set = { "security_review" => { "snippet" => "x = 1", "diagram" => "flowchart TD\n  A --> B" } }

        expect(step(set)["security_review"]).not_to have_key("diagram")
      end

      it "keeps a usable architecture reference diagram" do
        set = { "architecture" => { "reference" => { "diagram" => " flowchart TD\n  A --> B " } } }

        expect(step(set)["architecture"]["reference"]["diagram"])
          .to eq("flowchart TD\n  A --> B")
      end

      it "keeps only string prose in a reference, and only nonblank string tradeoffs" do
        reference = { "tagline" => "t", "explanation" => [ "e" ], "senior_lens" => 42,
                      "tradeoffs" => [ "a", { "odd" => 1 }, " ", 7 ] }
        set = { "architecture" => { "reference" => reference } }

        expect(step(set)["architecture"]["reference"]).to eq("tagline" => "t", "tradeoffs" => [ "a" ])
      end

      it "drops a reference that is not a hash" do
        [ "a stray string", [ "t" ], 42 ].each do |bad|
          set = { "architecture" => { "question" => "q", "reference" => bad } }
          expect(step(set)["architecture"]).not_to have_key("reference")
        end
      end

      it "drops a reference's tradeoffs when none is a usable string" do
        set = { "architecture" => { "reference" => { "tagline" => "t", "tradeoffs" => "one string" } } }

        expect(step(set)["architecture"]["reference"]).to eq("tagline" => "t")
      end

      it "drops an architecture reference diagram MermaidSource refuses, keeping the rest of the reference" do
        [ "", "sequenceDiagram\n  A->>B: hi", "%%{init: {}}%%\nflowchart TD\n  A --> B" ].each do |bad|
          set = { "architecture" => { "reference" => { "tagline" => "t", "diagram" => bad } } }
          expect(step(set)["architecture"]["reference"]).to eq("tagline" => "t")
        end
      end

      it "leaves a section that carries no diagram alone" do
        set = { "pattern" => { "question" => "q" } }

        expect(step(set)).to eq("pattern" => { "question" => "q" })
      end
    end

  describe "the intended set as a contract" do
    let(:full_set) do
      {
        "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" },
        "pattern"     => { "concept" => "memoization" }
      }
    end

    it "rejects a set missing an intended section, naming it" do
      expect {
        described_class.call(full_set.except("pattern"), language: "ruby_rails",
                             daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern])
      }.to raise_error(ProviderError::InvalidResponseError, /pattern/)
    end

    it "names every missing section, not just the first" do
      expect {
        described_class.call({}, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern])
      }.to raise_error(ProviderError::InvalidResponseError, /code_review.*pattern/)
    end

    it "treats a non-Hash value as missing" do
      expect {
        described_class.call(full_set.merge("pattern" => "oops"), language: "ruby_rails",
                             daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern])
      }.to raise_error(ProviderError::InvalidResponseError, /pattern/)
    end

    it "accepts extra sections the day did not intend" do
      extra = full_set.merge("challenge" => { "concept" => "caching" })

      result = described_class.call(extra, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern])

      expect(result.problem_set).to have_key("challenge")
    end

    it "warns when the provider returns a section the day did not intend" do
      extra = full_set.merge("challenge" => { "concept" => "caching" })

      expect(Rails.logger).to receive(:warn).with(/\[unrequested_sections\].*challenge/)

      described_class.call(extra, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern])
    end

    it "names what was intended alongside what arrived unasked for" do
      extra = full_set.merge("challenge" => { "concept" => "caching" })

      expect(Rails.logger).to receive(:warn).with(/code_review.*pattern/)

      described_class.call(extra, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern])
    end

    it "escapes a section name rather than letting it forge a log line" do
      forged = full_set.merge("challenge\nFATAL -- : owned" => { "concept" => "caching" })

      expect(Rails.logger).to receive(:warn) do |message|
        expect(message.lines.size).to eq(1)
        expect(message).to include('challenge\\nFATAL')
      end

      described_class.call(forged, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern])
    end

    it "stays quiet when the delivered set is exactly the intended one" do
      expect(Rails.logger).not_to receive(:warn)

      described_class.call(full_set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern])
    end

    it "reports a missing section rather than its unusable answer key" do
      expect {
        described_class.call(full_set, language: "ruby_rails",
                             daily: DailyKinds::DEFAULT, expected_keys: %w[code_review pattern ambiguity_hunt])
      }.to raise_error(ProviderError::InvalidResponseError, /ambiguity_hunt/)
    end
  end
end

RSpec.describe ProblemSetIngest, "formatting code" do
  def ingested(problem_set, language: "ruby_rails")
    described_class.call(problem_set, language: language, daily: DailyKinds::DEFAULT, expected_keys: problem_set.keys).problem_set
  end

  before do
    allow(CodeFormat).to receive(:all) { |snippets, language:| snippets.map { |code| "#{language}: #{code}" } }
  end

  it "formats each kind's code fields in the day's language and nothing else" do
    set = FakeService::EXERCISE_PROBLEM_SET.deep_dup.slice("code_review", "challenge", "parsons_problem")
    set["challenge"]["starter_code"] = "function start() {}"
    original = set.deep_dup
    result = ingested(set, language: "javascript")

    expect(result["code_review"]["snippet"]).to eq("javascript: #{original['code_review']['snippet']}")
    expect(result["challenge"]["starter_code"]).to eq("javascript: function start() {}")
    expect(result["code_review"]["question"]).to eq(original["code_review"]["question"])
    expect(result["parsons_problem"].to_json).not_to include("javascript: ")
  end

  it "formats a design comparison's pieces before they are arranged" do
    pieces = FakeService::EXERCISE_PROBLEM_SET.fetch("design_comparison").values_at("better_piece", "other_piece")
    section = ingested({ "design_comparison" => FakeService::EXERCISE_PROBLEM_SET.fetch("design_comparison").deep_dup })["design_comparison"]

    expect([ section["piece_a"], section["piece_b"] ]).to contain_exactly(*pieces.map { |piece| "ruby_rails: #{piece}" })
  end

  it "formats before the boundary checks run" do
    allow(CodeFormat).to receive(:all) { |snippets, **| snippets.map { |code| "#{code}\n" + ("x\n" * 30) } }
    set = { "code_review" => { "concept" => "n_plus_one", "snippet" => "a" },
            "design_comparison" => FakeService::EXERCISE_PROBLEM_SET.fetch("design_comparison").deep_dup }

    result = described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: set.keys)

    expect(result.unusable_sections.map(&:key)).to eq([ "design_comparison" ])
  end

  it "counts a code review's snippet after formatting, so code the formatter shortens is kept" do
    long_before_formatting = Array.new(ExerciseSection::CodeReview::MAX_SNIPPET_LINES + 1, "x = 1").join("\n")
    allow(CodeFormat).to receive(:all) { |snippets, **| snippets.map { |code| code.lines.first(5).join } }
    set = { "code_review" => FakeService::EXERCISE_PROBLEM_SET.fetch("code_review").deep_dup.merge("snippet" => long_before_formatting) }

    result = described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: set.keys)

    expect(result.unusable_sections).to be_empty
    expect(result.problem_set["code_review"]["snippet"].lines.size).to eq(5)
  end

  it "passes nothing when no section carries code" do
    ingested({ "pattern" => FakeService::EXERCISE_PROBLEM_SET.fetch("pattern").deep_dup })

    expect(CodeFormat).to have_received(:all).with([], language: "ruby_rails")
  end
end

RSpec.describe ProblemSetIngest, "pitched rung stamps" do
  let(:problem_set) do
    { "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
      "pattern"     => { "title" => "t", "why" => "w", "question" => "q", "concept" => "memoization" } }
  end

  def ingest(set, pitched_at:, eased_for: {})
    described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: set.keys,
                         pitched_at: pitched_at, eased_for: eased_for).problem_set
  end

  it "stamps every section with the rung it was pitched at" do
    result = ingest(problem_set, pitched_at: { "code_review" => "senior", "pattern" => "junior" })

    expect(result["code_review"]["pitched_at"]).to eq("senior")
    expect(result["pattern"]["pitched_at"]).to eq("junior")
  end

  it "replaces a provider-written rung and removes a provider-written eased flag" do
    set = problem_set.deep_dup
    set["code_review"].merge!("pitched_at" => "principal_engineer", "eased" => true)

    result = ingest(set, pitched_at: { "code_review" => "junior", "pattern" => "junior" })

    expect(result["code_review"]["pitched_at"]).to eq("junior")
    expect(result["code_review"]).not_to have_key("eased")
  end

  it "strips provider-written stamps from a section the day never asked for" do
    set = problem_set.merge("architecture" => { "question" => "q", "concept" => "sync_vs_async",
                                                "pitched_at" => "principal_engineer", "eased" => true })

    result = described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: problem_set.keys,
                                  pitched_at: { "code_review" => "junior", "pattern" => "junior" }).problem_set

    expect(result["architecture"]).not_to have_key("pitched_at")
    expect(result["architecture"]).not_to have_key("eased")
  end

  it "strips a stray source trace" do
    set = problem_set.deep_dup
    set["pattern"].merge!("source" => "forged-trace")

    result = ingest(set, pitched_at: { "code_review" => "junior", "pattern" => "junior" })

    expect(result["pattern"]).not_to have_key("source")
  end

  it "marks a section eased only when its concept is one the prompt was told to ease there" do
    result = ingest(problem_set, pitched_at: { "code_review" => "senior", "pattern" => "senior" },
                                 eased_for: { "code_review" => [ "n_plus_one" ], "pattern" => [ "n_plus_one" ] })

    expect(result["code_review"]["eased"]).to be(true)
    expect(result["pattern"]).not_to have_key("eased")
  end

  it "removes a provider-written eased flag even when no rung came with it" do
    set = problem_set.deep_dup
    set["code_review"]["eased"] = true

    result = ingest(set, pitched_at: { "code_review" => "junior", "pattern" => "junior" })

    expect(result["code_review"]).not_to have_key("eased")
  end

  it "stamps a section the day did not ask for when a rung is known for its kind, since it can still win its slot" do
    set = problem_set.merge("architecture" => { "question" => "q", "concept" => "sync_vs_async" })

    result = described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: problem_set.keys,
                                  pitched_at: { "code_review" => "junior", "pattern" => "junior", "architecture" => "senior" }).problem_set

    expect(result["architecture"]["pitched_at"]).to eq("senior")
  end

  it "strips provider copies but stamps nothing when no rungs are given" do
    set = problem_set.deep_dup
    set["code_review"].merge!("pitched_at" => "senior", "eased" => true)

    result = described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: set.keys).problem_set

    expect(result["code_review"]).not_to have_key("pitched_at")
    expect(result["code_review"]).not_to have_key("eased")
  end
end

RSpec.describe ProblemSetIngest, "refusal codes" do
  let(:comparison) { FakeService::EXERCISE_PROBLEM_SET.fetch("design_comparison").deep_dup }

  def ingest(set)
    described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: set.keys)
  end

  it "records the code of each section it refuses" do
    result = ingest("code_review" => { "concept" => "n_plus_one", "snippet" => " " }, "design_comparison" => comparison)

    expect(result.unusable_sections.sole).to have_attributes(key: "code_review", code: "code_review.snippet_missing")
  end

  it "records an undersized Parsons draft with its code, before any shuffle" do
    result = ingest("parsons_problem" => { "concept" => "idempotency", "blocks" => %w[a b c d] }, "design_comparison" => comparison)

    expect(result.unusable_sections.sole).to have_attributes(key: "parsons_problem", code: "parsons_problem.blocks_count")
    expect(result.problem_set).not_to have_key("parsons_problem")
  end

  it "raises with a Parsons draft's code when it has no blocks list and nothing usable is left" do
    expect { ingest("parsons_problem" => { "concept" => "idempotency", "question" => "q" }) }
      .to raise_error(ProviderError::UnusableSectionError) { |error| expect(error.code).to eq("parsons_problem.blocks_missing") }
  end

  it "raises with the refused section's code when nothing usable is left" do
    expect { ingest("code_review" => { "concept" => "n_plus_one", "snippet" => " " }) }
      .to raise_error(ProviderError::UnusableSectionError) { |error| expect(error.code).to eq("code_review.snippet_missing") }
  end
end

RSpec.describe ProblemSetIngest, "fixed concepts on a retry" do
  let(:set) { { "challenge" => { "question" => "q", "starter_code" => "s", "concept" => "n_plus_one" } } }
  it "raises when the returned concept is not the fixed one, before normalization can hide it" do
    expect { described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: [ "challenge" ], fixed_concepts: { "challenge" => "memoization" }) }
      .to raise_error(ProviderError::InvalidResponseError, /memoization/)
  end
  it "rejects a retry tagged with any different concept when n_plus_one was fixed" do
    mismatch = { "challenge" => set.fetch("challenge").merge("concept" => "memoization") }

    expect { described_class.call(mismatch, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: [ "challenge" ], fixed_concepts: { "challenge" => "n_plus_one" }) }
      .to raise_error(ProviderError::InvalidResponseError, /n_plus_one/)
  end
  it "refuses a wrong concept as such even when the section is also unusable, so the retry is not spent and tried again" do
    both = { "code_review" => { "question" => "q", "snippet" => "", "concept" => "memoization" } }

    expect { described_class.call(both, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: [ "code_review" ], fixed_concepts: { "code_review" => "n_plus_one" }) }
      .to raise_error(an_instance_of(ProviderError::InvalidResponseError).and(having_attributes(message: /n_plus_one/)))
  end
  it "drops sections the retry did not ask for instead of keeping them" do
    extra = set.merge("pattern" => { "question" => "q", "concept" => "memoization" })
    result = described_class.call(extra, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: [ "challenge" ], fixed_concepts: { "challenge" => "n_plus_one" }).problem_set
    expect(result.keys).to eq([ "challenge" ])
  end
end

RSpec.describe ProblemSetIngest, "with the second fixed kind" do
  describe "a design comparison" do
    def comparison(overrides = {})
      FakeService::EXERCISE_PROBLEM_SET.fetch("design_comparison").deep_dup.merge(overrides)
    end

    def ingested(problem_set)
      described_class.call(problem_set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: problem_set.keys).problem_set
    end

    def roll_better(position)
      allow(WeightedRoll).to receive(:pick).with(ExerciseSection::DesignComparison::POSITION_WEIGHTS).and_return(position)
    end

    it "shows the provider's pieces in the rolled order and records the position only in the answer key" do
      roll_better("a")
      section = ingested({ "design_comparison" => comparison })["design_comparison"]

      expect(section["piece_a"]).to eq(comparison["better_piece"])
      expect(section["piece_b"]).to eq(comparison["other_piece"])
      expect(section["answer_key"]["better"]).to eq("a")
      expect(section).not_to have_key("better_piece")
      expect(section).not_to have_key("other_piece")
    end

    it "overwrites pieces the provider placed itself" do
      roll_better("b")
      forged = comparison("piece_a" => "forged", "piece_b" => "forged")
      section = ingested({ "design_comparison" => forged })["design_comparison"]

      expect(section["piece_b"]).to eq(comparison["better_piece"])
      expect(section["piece_a"]).to eq(comparison["other_piece"])
    end

    it "leaves the comparison out when a piece or the answer key is unusable" do
      { comparison("other_piece" => "") => /other_piece/, comparison("answer_key" => {}) => /answer key/ }.each do |section, reason|
        result = described_class.call({ "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" }, "design_comparison" => section },
                                      language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: %w[code_review design_comparison])

        expect(result.problem_set.keys).to eq([ "code_review" ])
        expect(result.unusable_sections.sole).to have_attributes(key: "design_comparison", concept: "open_closed", reason: reason)
      end
    end

    it "holds the concept to the language vocabulary like any other section" do
      expect(ingested({ "design_comparison" => comparison("concept" => "invented") })["design_comparison"]["concept"]).to eq("other")
    end
  end

  describe "a payload with a shape in every slot" do
    let(:every_kind) { FakeService::EXERCISE_PROBLEM_SET.deep_dup }

    it "drops the slots the plan left empty, so no requested section is cut" do
      expected = %w[code_review design_comparison challenge plan_review]
      result = described_class.call(every_kind, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: expected).problem_set

      expect(result.keys).not_to include("pattern")
      expect(ExerciseSection.resolved_keys(result, daily: DailyKinds::DEFAULT)).to eq(%w[code_review design_comparison architecture plan_review])
      expect(ExerciseSection.resolved_keys(result, daily: DailyKinds::DEFAULT).size).to eq(ExerciseSection::MAX_SECTIONS)
    end

    it "never delivers more than MAX_SECTIONS, whatever the plan asked for" do
      plans = [ %w[code_review design_comparison], %w[code_review design_comparison pattern],
                %w[code_review design_comparison pattern challenge], %w[code_review design_comparison ambiguity_hunt] ]

      plans.each do |expected|
        result = described_class.call(FakeService::EXERCISE_PROBLEM_SET.deep_dup, language: "ruby_rails",
                                      daily: DailyKinds::DEFAULT, expected_keys: expected).problem_set
        expect(ExerciseSection.resolved_keys(result, daily: DailyKinds::DEFAULT).size).to be <= ExerciseSection::MAX_SECTIONS
        expect(ExerciseSection.resolved_keys(result, daily: DailyKinds::DEFAULT).first(2)).to eq(%w[code_review design_comparison])
      end
    end

    it "reads the slots from the pair it is given, so a daily third and a rotated third both stay" do
      daily  = [ ExerciseSection::Architecture, ExerciseSection::CodeReview ]
      result = described_class.call(every_kind, language: "ruby_rails", daily: daily,
                                                expected_keys: %w[architecture code_review challenge plan_review]).problem_set

      expect(result.keys).not_to include("pattern", "design_comparison")
      expect(ExerciseSection.resolved_keys(result, daily: daily)).to eq(%w[architecture code_review security_review plan_review])
    end

    it "keeps an unrequested extra when the day still has room" do
      set = { "code_review" => { "snippet" => "x = 1", "concept" => "n_plus_one" }, "pattern" => { "concept" => "memoization" } }
      result = described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: [ "code_review" ]).problem_set

      expect(result.keys).to eq(%w[code_review pattern])
    end
  end
end

RSpec.describe ProblemSetIngest, "multi-file code reviews" do
  let(:section) do
    { "concept" => "n_plus_one", "question" => "q", "scenario" => "s", "teaching_note" => "t",
      "file_1_path" => "app/models/order.rb", "file_1_code" => "a = 1\nb = 2", "file_1_changed" => [ "b = 2" ],
      "file_2_path" => "app/models/item.rb", "file_2_code" => "c = 3", "file_2_changed" => [ "c = 3" ] }
  end

  def ingest(set, code_review_files:)
    described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: set.keys,
                              code_review_files: code_review_files)
  end

  it "hands the planned file range to every kind's boundary check" do
    allow(ExerciseSection::CodeReview).to receive(:reject_unusable!)
    allow(ExerciseSection::Pattern).to receive(:reject_unusable!)
    set = { "code_review" => section, "pattern" => { "concept" => "memoization", "question" => "q" } }

    ingest(set, code_review_files: 2..3)

    expect(ExerciseSection::CodeReview).to have_received(:reject_unusable!)
      .with(set["code_review"], language: "ruby_rails", file_range: 2..3, mode: nil, support_mode: nil)
    expect(ExerciseSection::Pattern).to have_received(:reject_unusable!)
      .with(set["pattern"], language: "ruby_rails", file_range: 2..3, mode: nil, support_mode: nil)
  end

  it "keeps a multi-file section with its changed lines resolved against the formatted code" do
    allow(CodeFormat).to receive(:all) { |snippets, **| snippets.map { |code| "z = 0\n#{code}" } }

    result = ingest({ "code_review" => section }, code_review_files: 2..2)
    kept = result.problem_set.fetch("code_review")

    expect(result.unusable_sections).to be_empty
    expect(kept.values_at("file_1_changed_lines", "file_2_changed_lines")).to eq([ [ 3 ], [ 2 ] ])
    expect(ExerciseSection::CodeReview.files(kept).map(&:path)).to eq(%w[app/models/order.rb app/models/item.rb])
  end

  it "refuses a multi-file section on a single-file day" do
    result = ingest({ "code_review" => section, "pattern" => { "concept" => "memoization", "question" => "q" } }, code_review_files: 1..1)

    expect(result.unusable_sections.map(&:code)).to eq([ "code_review.snippet_missing" ])
  end
end

RSpec.describe ProblemSetIngest, "the canned multi-file code review" do
  it "comes through ingest on a two-file day with its changed lines resolved to line numbers" do
    result = described_class.call({ "code_review" => FakeService::MULTI_FILE_CODE_REVIEW.deep_dup }, language: "ruby_rails",
                                  daily: DailyKinds::DEFAULT, expected_keys: %w[code_review], code_review_files: 2..2)
    kept = result.problem_set.fetch("code_review")

    expect(result.unusable_sections).to be_empty
    expect(ExerciseSection::CodeReview.files(kept).size).to eq(2)
    expect(kept["file_1_changed_lines"]).to be_present.and(all(be_an(Integer)))
    expect(kept).not_to have_key("snippet")
  end
  it "checks its key's quote against the files" do
    result = described_class.call({ "code_review" => FakeService::MULTI_FILE_CODE_REVIEW.deep_dup }, language: "ruby_rails",
                                  daily: DailyKinds::DEFAULT, expected_keys: %w[code_review], code_review_files: 2..2)

    expect(result.key_notes.map(&:outcome)).to eq([ "ok" ])
    expect(result.problem_set.dig("code_review", "answer_key").keys).to eq(%w[issue why_it_matters fix files evidence])
  end

  def ingest_with_key(changes)
    section = FakeService::MULTI_FILE_CODE_REVIEW.deep_dup
    section["answer_key"] = section["answer_key"].merge(changes)
    described_class.call({ "code_review" => section }, language: "ruby_rails", daily: DailyKinds::DEFAULT,
                                                       expected_keys: %w[code_review], code_review_files: 2..2)
  end

  it "drops a key that fails, keeps the section and notes why" do
    {
      { "files" => [ "app/models/customer.rb" ] }                            => "files_unmatched",
      { "evidence" => [ FakeService::MULTI_FILE_CODE_REVIEW.dig("answer_key", "evidence", 0) ] } => "evidence_unlocated",
      { "fix" => " " }                                                       => "missing",
      { "evidence" => [ { "file" => "app/models/customer.rb", "quote" => "x" * (PlantedKey::MAX_LENGTH + 1) } ] } => "too_long"
    }.each do |changes, reason|
      result = ingest_with_key(changes)

      expect(result.unusable_sections).to be_empty
      expect(result.problem_set.fetch("code_review")).not_to have_key("answer_key")
      expect(result.key_notes.map(&:outcome)).to eq([ reason ]), changes.inspect
    end
  end
end

RSpec.describe ProblemSetIngest, "bug_hunt code reviews" do
  let(:section) do
    { "concept" => "array_mutation_pitfalls", "question" => "What's wrong?", "purpose" => "Remove every even number from nums.",
      "snippet" => "def remove_evens(nums)\n  nums.each { |n| nums.delete(n) if n.even? }\n  nums\nend",
      "diagram" => "graph TD; A-->B",
      "answer_key" => { "issue" => "`nums.delete(n)` skips the next element.", "why_it_matters" => "w", "fix" => "f",
                        "witness" => { "call" => "remove_evens([1, 2, 4, 5])", "expected" => "[1, 5]", "returns" => "[1, 4, 5]" },
                        "fixed_snippet" => "def remove_evens(nums) = nums.reject(&:even?)" } }
  end

  def ingest(set, mode:)
    described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: set.keys, code_review_mode: mode)
  end

  it "hands the day's mode to every kind's boundary check" do
    allow(ExerciseSection::CodeReview).to receive(:reject_unusable!)
    set = { "code_review" => section }

    ingest(set, mode: :bug_hunt)

    expect(ExerciseSection::CodeReview).to have_received(:reject_unusable!)
      .with(set["code_review"], language: "ruby_rails", file_range: 1..1, mode: :bug_hunt, support_mode: nil)
  end

  it "keeps a bug_hunt section with its purpose, its witness and no diagram" do
    result = ingest({ "code_review" => section }, mode: :bug_hunt)
    kept = result.problem_set.fetch("code_review")

    expect(result.unusable_sections).to be_empty
    expect(kept["purpose"]).to eq("Remove every even number from nums.")
    expect(kept).not_to have_key("diagram")
    expect(kept.dig("answer_key", "witness", "returns")).to eq("[1, 4, 5]")
    expect(kept.dig("answer_key", "fixed_snippet")).to be_present
  end

  it "refuses a bug_hunt section past the 10-line cap after formatting" do
    long = section.merge("snippet" => Array.new(11) { |index| "x#{index} = #{index}" }.join("\n"))

    result = ingest({ "code_review" => long, "pattern" => { "concept" => "memoization", "question" => "q" } }, mode: :bug_hunt)

    expect(result.unusable_sections.map(&:code)).to eq([ "code_review.bug_hunt_too_long" ])
  end

  it "notes the key as ok when its issue quotes the code" do
    result = ingest({ "code_review" => section }, mode: :bug_hunt)

    expect(result.key_notes.map(&:outcome)).to eq([ "ok" ])
  end

  it "drops a purpose sent on another mode, keeping the section a plain code review" do
    plain = section.except("diagram").merge("snippet" => "x = 1")

    kept = ingest({ "code_review" => plain }, mode: :application_code).problem_set.fetch("code_review")

    expect(kept).not_to have_key("purpose")
    expect(kept["answer_key"].keys).to eq(ExerciseSection::CodeReview::KEY_FIELDS)
  end
end

RSpec.describe ProblemSetIngest, "support mode stamps" do
  let(:problem_set) do
    { "code_review" => { "question" => "q", "snippet" => "s", "concept" => "n_plus_one" },
      "pattern"     => { "title" => "t", "why" => "w", "question" => "q", "concept" => "memoization" } }
  end
  let(:rungs) { { "code_review" => "junior", "pattern" => "junior" } }

  def ingest(set, **options)
    described_class.call(set, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: set.keys, pitched_at: rungs, **options).problem_set
  end

  it "is a server stamp" do
    expect(described_class::SERVER_STAMPS).to include("support_mode")
  end

  it "removes a provider-written support mode when the plan names none" do
    set = problem_set.deep_dup
    set["pattern"]["support_mode"] = "guided"

    expect(ingest(set)["pattern"]).not_to have_key("support_mode")
  end

  it "stamps the planned mode on the section of the kind that names it, and only there" do
    set = problem_set.merge("system_design" => FakeService::SystemDesign::INDEPENDENT.deep_dup)
    set["code_review"]["support_mode"] = "guided"

    result = ingest(set, support_modes: { "system_design" => "independent" })

    expect(result["system_design"]["support_mode"]).to eq("independent")
    expect(result["code_review"]).not_to have_key("support_mode")
  end

  it "refuses a mode it does not know" do
    expect { ingest(problem_set.deep_dup, support_modes: { "system_design" => "helped" }) }.to raise_error(ArgumentError)
  end

  ExerciseSection.all.product(ExerciseSection::SupportModes::MODES).each do |kind, mode|
    listed = kind.support_variants.map(&:mode).include?(mode)

    it "#{listed ? 'accepts' : 'refuses'} a #{mode} mode for #{kind.key}" do
      build = -> { described_class.new({}, language: "ruby_rails", daily: DailyKinds::DEFAULT, expected_keys: [ kind.key ],
                                         support_modes: { kind.key => mode }) }

      listed ? expect(&build).not_to(raise_error) : expect(&build).to(raise_error(ArgumentError))
    end
  end

  it "leaves the set unchanged when no plan names a mode" do
    expect(ingest(problem_set.deep_dup, support_modes: {})).to eq(ingest(problem_set.deep_dup))
  end
end
