require "rails_helper"

RSpec.describe RecallSafety do
  let(:question) { RecallQuestionBank.all.first }
  let(:section) { { "concept" => "build_vs_buy", "question" => "Which option meets the team's constraints?", "scenario" => "A team can build an internal tool or purchase one.", "options" => [ "Build", "Buy" ] } }
  let(:exercise) { DailyExercise.new(language: "ruby_rails", section_order: %w[architecture], problem_set: { "architecture" => section }) }

  it "requires a positive compatible context" do
    expect(described_class.safe?(question, exercise)).to be(true)
    exercise.problem_set["architecture"]["concept"] = "data_ownership"
    expect(described_class.safe?(question, exercise)).to be(false)
  end

  it "rejects direct and related reasoning even inside nested current content" do
    [ { "concept" => "array_mutation_pitfalls" }, { "options" => [ "Use array mutation to reduce memory" ] },
      { "reference" => { "explanation" => "Aliasing may change shared data." } } ].each do |collision|
      exercise.problem_set["architecture"] = section.merge(collision)
      expect(described_class.safe?(question, exercise)).to be(false)
    end
  end

  it "omits recall beside unsupported kinds even when a question lists their context" do
    (ExerciseSection.keys - %w[architecture pattern challenge]).each do |key|
      concept = ConceptVocabulary.for_section(key, exercise.language).first
      exercise.section_order = [ key ]
      exercise.problem_set = { key => section.merge("concept" => concept) }
      configured = question.with(safe_contexts: [ { "kind" => key, "concept" => concept } ])

      expect(described_class.safe?(configured, exercise)).to be(false), key
    end
  end

  describe "pattern and challenge contexts" do
    let(:contexts) { %w[pattern challenge].map { |kind| { "kind" => kind, "concept" => "open_closed" } } }
    let(:question) { RecallQuestionBank.all.first.with(safe_contexts: contexts) }

    def set_current(kind, **changes)
      exercise.section_order = [ kind ]
      exercise.problem_set = { kind => {
        "concept" => "open_closed", "title" => "Extension points", "why" => "Keep changes local.",
        "scenario" => "A studio has a list of booking rules.", "question" => "How would a second booking rule fit?"
      }.merge(changes.stringify_keys) }
    end

    it "accepts only configured kind and concept pairs with usable content" do
      %w[pattern challenge].each do |kind|
        set_current(kind)
        expect(described_class.safe?(question, exercise)).to be(true), kind
        set_current(kind, concept: "dependency_inversion")
        expect(described_class.safe?(question, exercise)).to be(false), kind
      end
    end

    it "requires the fields that describe the task" do
      { "pattern" => %w[title why scenario question], "challenge" => %w[scenario question] }.each do |kind, fields|
        fields.each do |field|
          set_current(kind)
          exercise.problem_set[kind].delete(field)
          expect(described_class.safe?(question, exercise)).to be(false), "#{kind} without #{field}"
        end
      end
      set_current("challenge", starter_code: { "body" => "def deliver; end" })
      expect(described_class.safe?(question, exercise)).to be(false)
    end

    it "rejects a context concept outside the current section vocabulary" do
      set_current("pattern", concept: "event_loop_blocking")
      javascript_context = question.with(safe_contexts: [ { "kind" => "pattern", "concept" => "event_loop_blocking" } ])

      [ "ruby_rails", "unknown", nil ].each do |language|
        exercise.language = language
        expect(described_class.safe?(javascript_context, exercise)).to be(false)
      end
      exercise.language = "javascript"
      expect(described_class.safe?(javascript_context, exercise)).to be(true)
    end

    it "checks exact question concept overlap even when the pair is listed" do
      set_current("challenge", concept: question.concept)
      same_concept = question.with(safe_contexts: [ { "kind" => "challenge", "concept" => question.concept } ])

      expect(described_class.safe?(same_concept, exercise)).to be(false)
    end

    it "requires the same question to clear the hint, starter and all active sections" do
      set_current("pattern")
      exercise.section_order << "challenge"
      exercise.problem_set["challenge"] = exercise.problem_set["pattern"].merge("starter_code" => "")
      expect(described_class.safe?(question, exercise)).to be(true)

      exercise.problem_set["challenge"]["starter_code"] = "records.sort!"
      expect(described_class.safe?(question, exercise)).to be(false)
      exercise.problem_set["challenge"]["starter_code"] = ""
      exercise.problem_set["pattern"]["teaching_note"] = "Think about aliasing."
      expect(described_class.safe?(question, exercise)).to be(false)
    end

    it "refuses an unexpected answer-key field even in an otherwise usable task" do
      %w[pattern challenge].each do |kind|
        set_current(kind, answer_key: nil)
        expect(described_class.safe?(question, exercise)).to be(false), kind
      end
    end
  end

  it "keeps controlled-input reasoning out of a React debounce challenge" do
    current = DailyExercise.new(language: "javascript", section_order: %w[challenge], problem_set: {
      "challenge" => { "concept" => "debouncing_throttling", "scenario" => "A product catalog shows query suggestions.",
        "question" => "Build a React search field. Display each edit immediately using useState, then fetch suggestions 300ms after typing stops." }
    })
    question = RecallQuestionBank.find("javascript-react-current-input", 1)

    expect(described_class.safe?(question, current)).to be(false)
  end

  it "checks every current section without changing the set" do
    exercise.section_order << "code_review"
    exercise.problem_set["code_review"] = { "concept" => "memoization", "issue" => "A hidden issue" }
    original = exercise.attributes.deep_dup
    expect(described_class.safe?(question, exercise)).to be(false)
    expect(exercise.attributes).to eq(original)
  end

  it "uses historical layout fallback without admitting a hidden kind" do
    exercise.section_order = nil
    exercise.problem_set = { "code_review" => section, "design_comparison" => section }
    expect(described_class.safe?(question, exercise)).to be(false)
  end

  it "fails closed on malformed or absent content" do
    [ {}, { "architecture" => nil }, { "architecture" => {} }, { "architecture" => { "concept" => "build_vs_buy" } } ].each do |set|
      exercise.problem_set = set
      expect(described_class.safe?(question, exercise)).to be(false)
    end
  end

  %w[answer_key planted_ambiguities].each do |field|
    it "rejects an architecture section carrying unexpected #{field} after ingest" do
      provider_set = { "architecture" => section.merge(field => [ "Choose the hosted option." ]) }
      exercise.problem_set = ProblemSetIngest.call(provider_set, language: "ruby_rails",
        expected_keys: %w[architecture], daily: DailyKinds::DEFAULT).problem_set

      expect(exercise.problem_set.fetch("architecture")).to have_key(field)
      expect(described_class.safe?(question, exercise)).to be(false)
    end
  end

  ExerciseSection.all_answer_key_fields.product([ nil, [], {}, "Hidden reasoning" ]).each do |field, value|
    it "rejects the presence of #{field} even with #{value.inspect}" do
      exercise.problem_set["architecture"][field] = value
      expect(described_class.safe?(question, exercise)).to be(false)
    end
  end
end
