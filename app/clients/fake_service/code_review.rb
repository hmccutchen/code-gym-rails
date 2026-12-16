module FakeService::CodeReview
  INDEPENDENT = {
    "question" => "This method recalculates a customer's loyalty tier every time it's called, even inside a loop over the whole customer list. What's the issue and how would you fix it?",
    "snippet" => <<~RUBY.strip,
      def loyalty_tier(customer)
        total = customer.orders.sum(&:total_cents)
        case total
        when 0...10_000 then "bronze"
        when 10_000...50_000 then "silver"
        else "gold"
        end
      end

      customers.each { |c| puts loyalty_tier(c) }
    RUBY
    "teaching_note" => "Look at what happens to the database each time this method runs inside the loop.",
    "concept" => "n_plus_one",
    "scenario" => "a nightly loyalty-tier recalculation job",
    "diagram" => "flowchart TD\n  A[\"Nightly job\"] --> B[\"loyalty_tier\"]\n  B --> C[(\"orders\")]",
    "answer_key" => {
      "issue" => "`customer.orders.sum(&:total_cents)` loads every order for each customer inside the loop.",
      "why_it_matters" => "The nightly job runs one orders query per customer, so it slows down as the customer list grows.",
      "fix" => "Sum the totals in one grouped query, or preload the orders before the loop."
    }
  }.freeze

  GUIDED = INDEPENDENT.merge(
    "parts" => [
      { "prompt" => "Where in this code does the problem start? Name the call and say what it does each time the method runs." },
      {
        "prompt" => "What goes wrong when the nightly job runs over every customer?",
        "best_option" => "The job runs one orders query per customer, so it slows down as the customer list grows.",
        "other_options" => [ "Customers with no orders get the wrong tier.", "The job runs out of memory loading every customer at once." ],
        "why" => "Each call sums through the customer's orders association, which queries the database inside the loop."
      },
      {
        "prompt" => "Which fix would you make?",
        "best_option" => "Sum every customer's order totals in one grouped query before the loop, and look each total up inside it.",
        "other_options" => [ "Cache the tier on the customer record after the first call." ],
        "why" => "One grouped query replaces a query per customer, so the job's query count stays fixed as customers grow."
      }
    ],
    "synthesis" => "In your own words, describe the issue, why it matters for this job and the fix you would make."
  ).freeze

  def self.section(prompt) = FakeService.asks_for_steps?(prompt, "code_review") ? GUIDED : INDEPENDENT
end
