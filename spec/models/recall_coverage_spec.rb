require "rails_helper"

RSpec.describe "Daily recall coverage across practice fixtures" do
  let(:prior_bank) do
    %w[ruby-array-alias ruby-memoization-input javascript-closure-binding].map do |id|
      RecallQuestionBank.find(id, 1)
    end
  end

  let(:observed_on) { Date.new(2026, 11, 15) }
  let(:ruby_history) do
    %w[array_mutation_pitfalls n_plus_one indexing transaction_safety background_jobs authorization]
      .to_h { |concept| [ [ concept, "ruby_rails" ], observed_on ] }
  end
  let(:javascript_history) do
    %w[closures event_loop_blocking prototype_chain promise_chaining memory_leaks_listeners]
      .to_h { |concept| [ [ concept, "javascript" ], observed_on ] }
  end
  let(:shared_history) do
    %w[service_boundaries api_versioning data_consistency_tradeoffs idempotency_at_scale sync_vs_async]
      .to_h { |concept| [ [ concept, "architecture" ], observed_on ] }
  end

  def architecture(concept, scenario, options)
    [ "architecture", { "concept" => concept, "scenario" => scenario, "question" => "Which approach fits the constraints, and why?",
      "options" => options } ]
  end

  def pattern(concept, title, why, question)
    [ "pattern", { "concept" => concept, "title" => title, "why" => why, "question" => question,
      "scenario" => "A small team maintains a museum's membership site." } ]
  end

  def challenge(concept, question)
    [ "challenge", { "concept" => concept, "title" => "Prepare a report", "question" => question,
      "scenario" => "An analyst uses the report when checking weekly invoices." } ]
  end

  def build_or_buy
    architecture("build_vs_buy", "A museum needs a badge printer by Friday. It has one engineer and a fixed budget.",
      [ "Write a tool in-house.", "Purchase a hosted tool." ])
  end

  def service_boundaries
    architecture("service_boundaries", "Two teams own different parts of an export tool. The export format changes each month.",
      [ "Keep both parts in one process.", "Put the formatting layer behind a separate interface." ])
  end

  def api_versioning
    architecture("api_versioning", "A mobile release removes a response field used by older clients. Updates can take a week.",
      [ "Keep the original endpoint for older clients.", "Ship the new response format under the original URL." ])
  end

  def deterministic_order
    challenge("deterministic_ordering", "List invoices by payment date. When dates match, list the lower invoice number first.")
  end

  def compatible_fixtures
    [
      [ "build versus buy", "ruby_rails", ruby_history, [ build_or_buy ] ],
      [ "service boundaries", "ruby_rails", ruby_history, [ service_boundaries ] ],
      [ "API versioning", "javascript", javascript_history, [ api_versioning ] ],
      [ "dependency inversion", "ruby_rails", ruby_history,
        [ pattern("dependency_inversion", "Dependency inversion", "An interface lets callers substitute another implementation.",
          "Design an export interface that supports two file formats.") ] ],
      [ "query objects", "ruby_rails", ruby_history,
        [ pattern("query_objects", "Query object", "Give the report's filter rules a single home.",
          "Design an interface for combining optional region and status filters.") ] ],
      [ "state lifting", "javascript", javascript_history,
        [ pattern("state_lifting", "Lift state", "Two components can share the parent's selection.",
          "Design a filter and a results panel that stay in sync.") ] ],
      [ "deterministic ordering", "ruby_rails", ruby_history, [ deterministic_order ] ],
      [ "semantic input validation", "javascript", javascript_history,
        [ challenge("semantic_input_validation", "Accept a delivery window only when the end comes after the start.") ] ],
      [ "debouncing", "javascript", javascript_history,
        [ challenge("debouncing_throttling", "After the last edit, wait 300 milliseconds before requesting address suggestions.") ] ],
      [ "two compatible sections", "ruby_rails", ruby_history, [ api_versioning, deterministic_order ] ],
      [ "shared past Architecture concept", "ruby_rails", shared_history, [ deterministic_order ] ]
    ]
  end

  def omitted_fixtures
    code_review = [ "code_review", { "concept" => "n_plus_one", "question" => "What would you change here?",
      "snippet" => "orders.each { |order| show(order.customer.name) }", "answer_key" => { "summary" => "Each row can issue a query." } } ]
    comparison = [ "design_comparison", { "concept" => "memoization", "question" => "Which version avoids repeated work?",
      "piece_a" => "def total; calculate; end", "piece_b" => "def total; @total ||= calculate; end", "answer_key" => "Choice B" } ]
    protected_sections = {
      "code review" => [ code_review ],
      "bug hunt" => [ [ "code_review", code_review.last.merge("purpose" => "Show the customers for all orders.", "question" => "Find the bug and propose a fix.") ] ],
      "design comparison" => [ comparison ],
      "security review" => [ [ "security_review", { "concept" => "sql_injection_prevention", "question" => "Find the vulnerability.", "snippet" => "find_customer(params[:id])" } ] ],
      "parsons" => [ [ "parsons_problem", { "concept" => "dependency_inversion", "question" => "Order the steps to build the export tool.",
        "blocks" => [ "Read the input", "Format the rows", "Create the destination", "Write to the destination", "Return the saved path" ] } ] ],
      "plan review" => [ [ "plan_review", { "concept" => "scope_creep", "question" => "Find the problem in this plan.", "plan_excerpt" => "Add a second report while fixing the first." } ] ],
      "ambiguity hunt" => [ [ "ambiguity_hunt", { "concept" => "missing_success_criteria", "request" => "Make the report better." } ] ],
      "pseudocode to code" => [ [ "pseudocode_to_code", { "concept" => "unhandled_empty_input", "question" => "Implement the output step.", "pseudocode" => "Read the rows; output the first." } ] ],
      "default keyed pair" => [ code_review, comparison ],
      "compatible and protected sections" => [ build_or_buy, code_review ],
      "malformed Architecture" => [ [ "architecture", { "concept" => "build_vs_buy", "question" => "Which should we choose?" } ] ]
    }
    protected_sections.map do |label, sections|
      [ label, "ruby_rails", ruby_history, sections ]
    end + [
      [ "only a direct-overlap encounter", "ruby_rails", { [ "n_plus_one", "ruby_rails" ] => observed_on },
        [ challenge("n_plus_one", "Load all orders and their customers without querying separately for each row.") ] ],
      [ "unseen concepts", "ruby_rails", {}, [ build_or_buy ] ],
      [ "inaccessible language history", "ruby_rails", javascript_history, [ build_or_buy ] ]
    ]
  end

  def offerable?(bank, language, encounters, sections)
    exercise = DailyExercise.new(language: language, section_order: sections.map(&:first), problem_set: sections.to_h)
    buckets = ConceptBucket.slice_for(language)
    candidates = bank.select { |question| buckets.include?(question.bucket) && RecallSafety.safe?(question, exercise) }
    RecallSelection.pick(questions: candidates, encounters: encounters, history: []).present?
  end

  def offers(bank, fixtures)
    fixtures.filter_map { |label, *args| label if offerable?(bank, *args) }
  end

  it "expands coverage for populated histories across reviewed contexts while the original bank stays restricted" do
    expect(offers(prior_bank, compatible_fixtures)).to eq([ "build versus buy" ])

    widened = offers(RecallQuestionBank.all, compatible_fixtures)
    expect(widened.size).to be > compatible_fixtures.size / 2
    expect(widened).to include("API versioning", "query objects", "state lifting", "deterministic ordering",
      "semantic input validation", "two compatible sections", "shared past Architecture concept")
  end

  it "continues to omit protected mixtures, overlaps, malformed sections and absent usable history" do
    expect(offers(prior_bank, omitted_fixtures)).to be_empty
    expect(offers(RecallQuestionBank.all, omitted_fixtures)).to be_empty
  end
end
