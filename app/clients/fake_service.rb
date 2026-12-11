# Only transport is faked; #call answers by request.purpose from REPLIES, and a reply that needs a section or kind reads it from the prompt.
class FakeService < AiService
  def self.provider_key = "fake"
  def self.available? = Rails.env.local?

  def self.judges_review_prose? = true

  EXERCISE_PROBLEM_SET = {
    "code_review" => {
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
    },
    "design_comparison" => {
      "title" => "Where shipping rates come from",
      "scenario" => "A checkout service quotes shipping for each order. The team adds a new carrier about once a month, and each carrier has its own rate rule.",
      "question" => "Which piece fits this system better, and which stated fact decides it?",
      "better_piece" => <<~RUBY.strip,
        class ShippingQuote
          RATES = {
            "ups"   => UpsRate,
            "fedex" => FedexRate
          }.freeze

          def initialize(carrier)
            @rate = RATES.fetch(carrier).new
          end

          def cost_cents(order)
            @rate.cost_cents(order)
          end
        end
      RUBY
      "other_piece" => <<~RUBY.strip,
        class ShippingQuote
          def initialize(carrier)
            @carrier = carrier
          end

          def cost_cents(order)
            case @carrier
            when "ups"   then UpsRate.new.cost_cents(order)
            when "fedex" then FedexRate.new.cost_cents(order)
            else raise KeyError, @carrier
            end
          end
        end
      RUBY
      "answer_key" => {
        "deciding_fact" => "A new carrier is added about once a month.",
        "principle" => "Open for extension, closed for modification: a new carrier should be a new class, not an edit to existing code.",
        "why_other_fails" => "Every new carrier means editing the case statement in cost_cents, so each monthly change touches code that already works."
      },
      "concept" => "open_closed"
    },
    "pattern" => {
      "title" => "Service Object",
      "why" => "Keeps a multi-step business operation out of the model and controller so it can be tested and reused on its own.",
      "question" => "When would you reach for a service object instead of adding another method to the model?",
      "scenario" => "checkout logic that charges a card, updates inventory, and sends a receipt email",
      "teaching_note" => "Count how many unrelated responsibilities the operation currently touches.",
      "concept" => "service_objects",
      "answer_scaffold" => [
        "Where this logic lives today:",
        "How you would call the service object:",
        "What you would test first:"
      ]
    },
    "challenge" => {
      "title" => "Cache the expensive lookup",
      "question" => "Implement a method that returns a customer's lifetime order count without recalculating it on every call within the same request.",
      "scenario" => "a customer profile page that renders the order count in three different places",
      "starter_code" => "",
      "teaching_note" => "Think about what should persist across calls within one request but not across requests.",
      "concept" => "memoization"
    },
    "architecture" => {
      "title" => "Synchronous or async receipt emails",
      "scenario" => "Checkout currently emails a receipt synchronously. Traffic has grown enough that email delivery now visibly slows down the checkout response.",
      "question" => "Would you move receipt delivery to a background job, and how would you justify that tradeoff?",
      "options" => [ "Keep it synchronous but add a timeout", "Move it to a background job via Solid Queue" ],
      "teaching_note" => "Weigh checkout latency against the complexity of a job retry/failure path.",
      "concept" => "service_boundaries",
      "answer_scaffold" => [
        "Which option, and why:",
        "What you would need to handle if delivery fails:"
      ],
      "reference" => {
        "tagline" => "Move slow, non-critical work off the request path.",
        "explanation" => "A background job absorbs email latency without blocking checkout, at the cost of needing to handle delivery failures asynchronously.",
        "tradeoffs" => [
          "Faster checkout response",
          "Harder to guarantee the receipt was sent before the page renders"
        ],
        "senior_lens" => "A senior engineer asks whether the user needs to see confirmation before the response returns, not just whether the code is slow.",
        "diagram" => ""
      }
    },
    "security_review" => {
      "title" => "Mass assignment on profile update",
      "question" => "What security vulnerability exists here, and how would you mitigate it?",
      "snippet" => <<~RUBY.strip,
        def update
          current_user.update(params[:user])
          redirect_to profile_path
        end
      RUBY
      "scenario" => "a self-service profile update endpoint",
      "teaching_note" => "Consider what happens if the submitted params hash includes a key nobody intended to expose.",
      "concept" => "mass_assignment_protection",
      "reference" => {
        "tagline" => "Never pass raw params straight into update.",
        "explanation" => "Without strong params, an attacker can submit unexpected attributes (like admin flags) alongside the form fields.",
        "code_example" => <<~RUBY.strip,
          def update
            current_user.update(user_params)
            redirect_to profile_path
          end

          private

          def user_params
            params.require(:user).permit(:name, :email)
          end
        RUBY
        "senior_lens" => "Permit an explicit allowlist, never an inferred one."
      },
      "answer_key" => {
        "vulnerability" => "`current_user.update(params[:user])` assigns every submitted attribute.",
        "exploit" => "A user adds an admin flag to the form post and grants themselves admin rights.",
        "mitigation" => "Update from strong params that permit only the profile fields."
      }
    },
    "parsons_problem" => {
      "title" => "Build a safe divide",
      "scenario" => "a pricing calculator that divides a total by a quantity",
      "question" => "Arrange these blocks into the correct working solution",
      "blocks" => [
        "def safe_divide(total, quantity)",
        "  return 0 if quantity.zero?",
        "  total / quantity.to_f",
        "end"
      ],
      "teaching_note" => "Think about what should happen before any division is attempted.",
      "concept" => "idempotency"
    },
    "plan_review" => {
      "title" => "Add response caching to the profile endpoint",
      "scenario" => "a profile page that's slow under load",
      "plan_excerpt" => <<~PLAN.strip,
        1. Cache the profile response in Rails.cache for exactly 300 seconds — a magic number chosen because it felt about right.
        2. While we're in here, also add an admin-only endpoint to manually clear any user's cache, since that might be handy someday.
        3. Skip cache invalidation on profile update — the 300-second expiry will eventually catch it, so stale data for up to 5 minutes after a save is fine.
      PLAN
      "question" => "What's wrong with this plan, and what would you push back on before approving it?",
      "teaching_note" => "Look at where a number appears with no stated reason, where the scope grew past the original ask, and where a user-visible behavior quietly changed.",
      "concept" => "unjustified_constant",
      "answer_scaffold" => [
        "What's wrong:",
        "What you'd push back on before approving:"
      ],
      "answer_key" => {
        "flaws" => [
          { "category" => "technical_anti_pattern", "flaw" => "`exactly 300 seconds` is a magic number with no stated reason.",
            "pushback" => "Ask what staleness the page can tolerate, and name the constant after it." },
          { "category" => "scope_creep", "flaw" => "`also add an admin-only endpoint` grows the change past the ask.",
            "pushback" => "Ask for the endpoint as its own change, if it is needed at all." },
          { "category" => "unflagged_behavior_change", "flaw" => "`Skip cache invalidation on profile update` shows stale data after a save.",
            "pushback" => "Ask for invalidation on update, or for the stale window to be flagged to users." }
        ]
      }
    },
    "ambiguity_hunt" => {
      "title" => "Add a leaderboard to the dashboard",
      "scenario" => "a request dropped into the team's backlog with no further detail",
      "request" => "Can we add a leaderboard showing our top performers? Should be easy to slot into the dashboard.",
      "planted_ambiguities" => [
        "Which metric ranks performers (streak length? sections answered? review ratings?) is never stated",
        "Whether the leaderboard is team-wide or scoped to some subset of users is never stated",
        "How ties are broken is never addressed",
        "Whether a user can opt out of appearing on the leaderboard is never addressed"
      ],
      "question" => "What would you need clarified before writing a spec for this?",
      "teaching_note" => "Read the request as if you had to start writing code from it right now — where would you have to just guess?",
      "concept" => "missing_success_criteria"
    },
    "pseudocode_to_code" => {
      "title" => "Merge overlapping ranges",
      "scenario" => "collapsing overlapping maintenance windows before they go on a status page",
      "problem_statement" => "Given a list of [start, end] ranges in no particular order, return the smallest list of ranges covering exactly the same span, merging any that overlap or touch. The list may be empty.",
      "question" => "Write pseudocode for this, then translate it.",
      "teaching_note" => "Think about what has to be true about the order of the ranges before any merging step can work.",
      "concept" => "unhandled_empty_input",
      "answer_key" => {
        "missable_requirements" => [
          "An empty list returns an empty list; a plan that reads the first range first fails on it.",
          "Ranges that touch merge; a plan that merges only strict overlaps leaves them apart."
        ]
      }
    }
  }.merge("system_design" => SystemDesign::INDEPENDENT, "debugging" => Debugging::DUPLICATE_CHARGE).freeze

  MULTI_FILE_CODE_REVIEW = {
    "question" => "This change makes a customer's lifetime total a method instead of a stored column. What does it break, and how would you fix it?",
    "teaching_note" => "Look at where the job calls the new method, and count the queries one run makes.",
    "concept" => "n_plus_one",
    "scenario" => "a monthly loyalty report emailed to every customer",
    "file_1_path" => "app/models/customer.rb",
    "file_1_code" => <<~RUBY.strip,
      class Customer < ApplicationRecord
        has_many :orders

        def lifetime_total_cents
          orders.sum(:total_cents)
        end
      end
    RUBY
    "file_1_changed" => [ "def lifetime_total_cents", "orders.sum(:total_cents)" ],
    "file_2_path" => "app/jobs/loyalty_report_job.rb",
    "file_2_code" => <<~RUBY.strip,
      class LoyaltyReportJob < ApplicationJob
        def perform
          Customer.find_each do |customer|
            LoyaltyMailer.with(customer: customer, total: customer.lifetime_total_cents).report.deliver_later
          end
        end
      end
    RUBY
    "file_2_changed" => [],
    "answer_key" => {
      "issue" => "`orders.sum(:total_cents)` now runs once per customer inside `Customer.find_each` in the report job.",
      "why_it_matters" => "The report makes one sum query per customer, so it slows down as the customer list grows.",
      "fix" => "Compute every total in one grouped query in the job, or keep a stored total the model updates when an order changes.",
      "files" => [ "app/models/customer.rb", "app/jobs/loyalty_report_job.rb" ],
      "evidence" => [
        { "file" => "app/models/customer.rb", "quote" => "orders.sum(:total_cents)" },
        { "file" => "app/jobs/loyalty_report_job.rb", "quote" => "Customer.find_each do |customer|" }
      ]
    }
  }.freeze

  REVIEW_SECTION = {
    "rating" => "solid",
    "correct" => [ "Correctly identified the core issue." ],
    "missed" => [ "Didn't mention the specific fix." ],
    "better_questions" => [ "What would happen under concurrent access?" ],
    "next_step" => "Review the referenced concept material once more.",
    "improved_code" => "",
    "essential_gaps" => []
  }.freeze

  DIFFICULTY_REASON = "Rated from the problem text alone, with no sight of anyone's answer."

  CONCEPT_REFERENCE = {
    "tagline" => "One clear rule, not a grab-bag of tips.",
    "explanation" => "This concept has one core idea worth internalizing, with a couple of situations where it matters most.",
    "code_example" => <<~RUBY.strip,
      # A short, annotated example demonstrating the concept.
      def example
        true
      end
    RUBY
    "senior_lens" => "A senior engineer reaches for this automatically, without having to reason it out each time.",
    "guide_plain_language" =>
      "Stated without the jargon: there is one thing this concept asks you to notice, and once you have noticed it the " \
      "rest follows. Everything else written about it is commentary on that one thing.",
    "guide_worked_example" => <<~EXAMPLE.strip,
      orders.each { |order| render_total(order.customer.name) }

      orders.includes(:customer).each { |order| render_total(order.customer.name) }

      The slow page is what happens when the association is never loaded:
      touching it per row is what issues a query per row. Load it up front and
      the extra queries stop, because they were only ever that omission.
    EXAMPLE
    "guide_pitfalls" =>
      "The appealing wrong idea is that this only matters at scale, so it can wait. It matters as soon as the code is " \
      "read by someone who did not write it, which is usually sooner.",
    "ladder_junior" => "One obvious instance in a short method, where the fix is a single change.",
    "ladder_mid_level" => "The instance sits in realistic code nobody has flagged, so the reader has to find it.",
    "ladder_senior" => "The instance hides behind a helper or a callback, so finding it means tracing a call path.",
    "ladder_principal_engineer" => "The fix has a real cost elsewhere, and the answer weighs that cost against leaving it.",
    "lesson" => {
      "definition" => "One rule that decides how the code behaves.",
      "comparison" => "Like a recipe step you skip once and pay for in every dish after.",
      "comparison_limit" => "A recipe fails where you can taste it; code can fail where nobody looks.",
      "misunderstanding" => "People think it only matters later. It matters as soon as someone else reads the code.",
      "situations" => [ "A page that slows down as data grows.", "A loop that touches a related record." ],
      "habits" => [ { "habit" => "Count what the code does per row.", "catch" => "A count can look fine on small test data." } ],
      "carry_question" => "What does this do once per row?",
      "quick_test" => "Run it with ten rows, then a thousand, and compare."
    }
  }.freeze

  CONCEPT_LADDER = CONCEPT_REFERENCE.slice(*ConceptReference::LADDER_FIELDS).freeze

  RECOGNITION_GUIDE = {
    "questions" => "Ask what the code is trying to guarantee, then whether anything on the page actually enforces it.",
    "contrast" => "Two methods of the same shape: in one a check stands between the input and the write, and in the other " \
                  "nothing does. The question that told them apart was where the guarantee is enforced.",
    "misfires" => "This way of looking flags guarantees that a caller already enforces, and it misses ones enforced nowhere at all."
  }.freeze

  # Differs from EXPLAIN_DIFFERENTLY_TEXT so a spec that confuses the two surfaces fails.
  CONCEPT_ALTERNATE_TEXT =
    "Picture a library where every book you request is fetched by a separate courier trip. One trip for one book is " \
    "fine; a hundred trips for a hundred books is the whole afternoon gone. The fix is always the same shape — ask " \
    "for everything you know you need in one trip, which Rails calls eager loading."

  EXPLAIN_DIFFERENTLY_TEXT =
    "Think of it like a relay race — each service object is one runner, and its only job is to hand off cleanly " \
    "to the next one. If a single method complains about doing too much, that's the same as one runner trying to " \
    "run the whole race alone."

  FOLLOW_UP_ANSWER_TEXT =
    "Focus on the boundary of the operation: what MUST happen before returning success, and what could safely " \
    "happen after. That's what separates a synchronous responsibility from something a background job can own."

  PSEUDOCODE_CRITIQUE = {
    "gaps_found" => true,
    "gaps" => [ "Your plan never says what happens when the input list is empty — the first step reads a first element that will not be there." ]
  }.freeze

  # Keeps the canned plan's missing empty-list check; adding a guard would let the faithfulness specs test nothing.
  PSEUDOCODE_TRANSLATION = <<~RUBY.strip
    def merge_ranges(ranges)
      sorted = ranges.sort_by(&:first)
      merged = [ sorted.first ]
      sorted.drop(1).each do |range|
        last = merged.last
        if range.first <= last.last
          merged[-1] = [ last.first, [ last.last, range.last ].max ]
        else
          merged << range
        end
      end
      merged
    end
  RUBY

  DUCK_RESPONSE_TEXT =
    "What would happen to that method if it ran a hundred times in one request — where would the slowdown show up?"

  def self.review_section(prompt)
    return ImmediateFinding.grade(prompt).to_json if prompt.start_with?(FindingTargetPrompt::IMMEDIATE)
    return PrReview.grade(prompt).to_json if prompt.start_with?('Grade ONLY the "code_review" PR Review section')

    section = prompt[/(?:Grade ONLY|Walk through) the "(\w+)" section/, 1]
    raise "FakeService could not extract the section key from the review prompt" if section.blank?

    REVIEW_SECTION.to_json
  end

  def self.judge_verdict(prompt, system)
    return ImmediateFinding.judgment(prompt) if system&.include?("The learner should finish in two to five minutes.")
    return PrReview.judgment(prompt) if prompt.start_with?("The public PR Review artifact:\n")
    return Debugging.judgment(prompt) if prompt.start_with?("What the engineer sees first:\n")

    kind = ExerciseSection.find(prompt[/^Section kind: (\w+)$/, 1])
    { "status" => "keep", "better" => kind&.judge_solve_options&.last }.compact
  end

  def self.difficulty_assessment(prompt)
    # Intersected with the registry so a snippet's own "## Heading" line can't shift the levels.
    sections = prompt.scan(/^## (\w+)$/).flatten & ExerciseSection.keys
    raise "FakeService could not extract any section key from the difficulty prompt" if sections.empty?

    levels = DailyResponse::DIFFICULTY_LEVELS
    sections.each_with_index.to_h do |section, index|
      [ section, { "level" => levels[index % levels.size], "reason" => DIFFICULTY_REASON } ]
    end
  end

  def self.exercise_problem_set(prompt)
    return ImmediateFinding.problem_set(prompt) if prompt.match?(/\AWrite a fresh [^\n]+ application taking two to five minutes\.\n/)

    sections = Debugging.with_case(EXERCISE_PROBLEM_SET.merge("system_design" => SystemDesign.section(prompt)), prompt)
    target = prompt[/^- Private PR Review target: (\w+)\./, 1]
    return sections.merge("code_review" => PrReview.section(target)) if target

    prompt.include?(%("file_1_path")) ? sections.merge("code_review" => MULTI_FILE_CODE_REVIEW) : sections
  end

  private_class_method :review_section, :judge_verdict, :difficulty_assessment, :exercise_problem_set

  REPLIES = {
    "generate_exercise"           => ->(prompt) { exercise_problem_set(prompt).to_json },
    "retry_section"               => ->(prompt) { exercise_problem_set(prompt).to_json },
    "review_response"             => ->(prompt) { review_section(prompt) },
    "assess_difficulty"           => ->(prompt) { difficulty_assessment(prompt).to_json },
    "generate_concept_reference"  => CONCEPT_REFERENCE.to_json,
    "generate_concept_ladder"     => CONCEPT_LADDER.to_json,
    "generate_recognition_guide"  => RECOGNITION_GUIDE.to_json,
    "explain_concept_differently" => CONCEPT_ALTERNATE_TEXT,
    "explain_differently"         => EXPLAIN_DIFFERENTLY_TEXT,
    "review_follow_up"            => FOLLOW_UP_ANSWER_TEXT,
    "duck_thread"                 => DUCK_RESPONSE_TEXT,
    "pseudocode_critique"         => PSEUDOCODE_CRITIQUE.to_json,
    "pseudocode_translate"        => PSEUDOCODE_TRANSLATION,
    "judge_section"               => ->(prompt, &system) { judge_verdict(prompt, system&.call).to_json },
    "judge_review"                => { "status" => "keep" }.to_json,
    "extract_learner_items"       => { "items" => [] }.to_json,
    "explanation_reply"           => { "sound" => "You named what the concept does.", "correction" => nil }.to_json,
    "generate_recall_question"    => Recall::QUESTION.to_json,
    "judge_recall_question"       => ->(prompt) { Recall.verdict(prompt).to_json }
  }.freeze

  def check_key = :accepted

  private

  # Raises bare RuntimeErrors because the job turns ProviderError into a user-facing message that hides the bug.
  def call(request)
    reply = REPLIES.fetch(request.purpose) { raise "FakeService has no reply for purpose: #{request.purpose.inspect}" }
    text  = reply.respond_to?(:call) ? reply.call(request.prompt) { request.system } : reply

    { text: text, input_tokens: 0, output_tokens: 0, model: "fake", cache_read_tokens: 0, cache_write_tokens: 0 }
  end

  def build_connection = nil

  def routed_model(_purpose) = "fake"
end
