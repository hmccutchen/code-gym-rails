module FakeService::Debugging
  DUPLICATE_CHARGE = {
    "title" => "A customer charged twice",
    "scenario" => "A shop charges a card in a background job after checkout. The job retries when the payment provider times out. " \
                  "Support reports a few customers charged twice this week.",
    "symptom" => "Order 4471 shows two successful charges of $38.00, 31 seconds apart, with the same card and different charge ids.",
    "question" => "What could cause two charges for one order, and what would you check first?",
    "teaching_note" => "List the ways one order could reach the charge step twice before deciding which one happened.",
    "concept" => "duplicate_side_effect",
    "answer_key" => {
      "stages" => [
        {
          "evidence" => "The job log for order 4471 shows one enqueue at 10:02:11, a provider timeout at 10:02:41, and a retry at " \
                        "10:02:42 that charged again. The provider's dashboard shows the first charge succeeded at 10:02:40.",
          "prompt" => "What does this log tell you, and which causes can you now rule out?"
        },
        {
          "evidence" => "The charge request sends no idempotency key. The provider accepts an Idempotency-Key header and returns " \
                        "the first charge for a repeated key.",
          "prompt" => "Diagnose the cause, propose a fix, and say how you would verify it."
        }
      ],
      "causes" => [ "The job retries after a timeout without an idempotency key, so a charge that succeeded is made again." ],
      "causal_chain" => [
        "The provider charges the card but answers after the job's 30-second timeout.",
        "The job treats the timeout as a failure and retries.",
        "The retry sends a new charge request with no idempotency key, so the provider charges again."
      ],
      "alternatives" => [
        "A double click at checkout enqueued two jobs; ruled out by the single enqueue in the log.",
        "Two workers picked up the same job; ruled out because the second attempt is logged as a retry of the first."
      ],
      "discriminating_observations" => [
        "One enqueue but two charge attempts, the second after a timeout.",
        "The first charge succeeded at the provider before the timeout was recorded."
      ]
    }
  }.freeze

  TIME_ZONE_TEST = {
    "title" => "A test that fails late in the evening",
    "scenario" => "A team's test suite passes during the day but one test fails when CI runs after 7pm in New York.",
    "symptom" => "expected due_on to eq 2026-03-14, got 2026-03-15 (spec/models/invoice_spec.rb:12)",
    "question" => "What could make this test depend on the time of day, and what would you look at first?",
    "teaching_note" => "Ask which clock each date in the test comes from.",
    "concept" => "timing_boundary",
    "answer_key" => {
      "stages" => [
        {
          "evidence" => "The test builds the expected date with Date.today. The model sets due_on with Time.current.to_date. " \
                        "The app's time zone is UTC and the CI machine's is America/New_York.",
          "prompt" => "Diagnose the cause, propose a fix, and say how you would check it no longer depends on the hour."
        }
      ],
      "causes" => [ "Date.today reads the machine's zone while Time.current reads the app's, and they differ after 7pm in New York." ],
      "causal_chain" => [
        "After 7pm in New York it is already the next day in UTC.",
        "The model's date, from the app's UTC zone, moves to the next day.",
        "The test's date, from the machine's zone, does not, so they differ by one."
      ],
      "alternatives" => [ "A seed that changes the data each run; ruled out because only the hour decides whether it fails." ],
      "discriminating_observations" => [ "The two dates come from different clocks in different time zones." ]
    }
  }.freeze

  GUIDED = DUPLICATE_CHARGE.merge(
    "hint" => "List every path that could send a charge for one order, then find the record that shows how many times the job ran.",
    "answer_key" => DUPLICATE_CHARGE["answer_key"].merge("stages" => [
      DUPLICATE_CHARGE.dig("answer_key", "stages", 0).merge(
        "hint" => "Line up when the provider says the first charge succeeded with when the job decided it had failed."
      ),
      DUPLICATE_CHARGE.dig("answer_key", "stages", 1).merge(
        "hint" => "Ask what the second request could send so the provider can tell a retry from a new charge, and how to force a timeout in a test."
      )
    ])
  ).freeze

  CACHE_STAMPEDE = {
    "title" => "Slow category pages after every deploy",
    "scenario" => "A catalog site caches each category's product list for ten minutes. Twelve app servers sit behind a load balancer, " \
                  "and a deploy restarts all of them within a minute. The database team reports a load spike after each deploy.",
    "symptom" => "For about 90 seconds after each deploy, p95 latency on /categories/* rises from 120 ms to 4.8 s and database CPU " \
                 "reaches 98%. It recovers with no action taken. Between deploys it stays under 150 ms.",
    "question" => "What could cause a slowdown that starts with each deploy and clears by itself, and what would you check first?",
    "teaching_note" => "Ask what a restart resets, and what every server does with its first requests afterwards.",
    "concept" => "cache_stampede",
    "answer_key" => {
      "stages" => [
        {
          "evidence" => "The slow query log during the spike shows the same product-list query, with identical parameters, running 340 " \
                        "times in 20 seconds. Between deploys it runs about 15 times a minute. No single run takes longer than 900 ms.",
          "prompt" => "What does the repeated query tell you, and which causes can you now rule out?"
        },
        {
          "evidence" => "Each server caches in its own memory, so a restart empties it. On a miss, a request runs the query and writes " \
                        "the result, and nothing stops other requests for the same key from running it too until that write lands.",
          "prompt" => "Diagnose the cause, propose a fix, and say how you would confirm it at the next deploy."
        }
      ],
      "causes" => [ "Each restart empties the per-server cache, and concurrent misses on one key all run the expensive query at once." ],
      "causal_chain" => [
        "The deploy restarts every server, emptying its in-memory cache.",
        "The first requests for each category all miss at the same moment.",
        "Every request that missed runs the product-list query instead of waiting for one to fill the cache.",
        "Hundreds of identical queries saturate the database until the caches fill again."
      ],
      "alternatives" => [
        "A slow migration in the deploy; ruled out because no single query is slow and the spike clears with no schema change.",
        "New code with an N+1 query; ruled out because the same code stays fast between deploys."
      ],
      "discriminating_observations" => [
        "One query with identical parameters runs hundreds of times in seconds right after a restart.",
        "Latency recovers as the caches fill, with no change to code or data."
      ]
    }
  }.freeze

  MIGRATION_LOCK = {
    "title" => "Checkout failing while the rest of the shop works",
    "scenario" => "An online shop runs its storefront and checkout against one PostgreSQL primary. A release at 14:00 ran its " \
                  "database migrations while traffic was live. Browsing kept working, but on-call was paged for checkout.",
    "symptom" => "From 14:02 to 14:19, 61% of POST /checkout requests returned 503 after the 30-second request timeout. Product " \
                 "pages, search and account pages stayed under 200 ms. App server CPU and memory were normal throughout.",
    "question" => "What could make checkout fail while the rest of the site stays fast, and what would you check first?",
    "teaching_note" => "Ask what checkout does that browsing never does, and what else changed at 14:00.",
    "concept" => "lock_contention",
    "answer_key" => {
      "stages" => [
        {
          "evidence" => "During the incident, pg_stat_activity shows 140 sessions waiting with wait_event_type Lock, all running " \
                        "INSERT INTO orders or UPDATE orders. One session from the deploy host has run since 14:01: " \
                        "CREATE INDEX index_orders_on_coupon_code ON orders (coupon_code).",
          "prompt" => "What does this tell you about why only checkout failed, and what would you do right now to contain it?"
        },
        {
          "evidence" => "The orders table has 220 million rows. The migration does not use CREATE INDEX CONCURRENTLY, and the " \
                        "migration runner sets no lock_timeout. The index finished at 14:19, the minute checkout recovered.",
          "prompt" => "Diagnose the cause, propose a fix for this release and for future ones, and say how you would verify it."
        }
      ],
      "causes" => [ "A non-concurrent CREATE INDEX on the large orders table held a lock that blocked every write to orders until it finished." ],
      "causal_chain" => [
        "The release ran CREATE INDEX on orders without CONCURRENTLY.",
        "Building the index holds a lock that allows reads but blocks inserts and updates.",
        "Every checkout write to orders waited behind it until the request timed out.",
        "Pages that only read orders, or never touch it, stayed fast."
      ],
      "alternatives" => [
        "The payment provider was down; ruled out because the waiting sessions are database writes, not outbound calls.",
        "The release's checkout code was slow; ruled out because checkout recovered at 14:19 with no rollback, when the index finished."
      ],
      "discriminating_observations" => [
        "Only sessions writing to orders waited on a lock, all behind one session from the deploy host.",
        "Checkout recovered the same minute the index build finished."
      ]
    }
  }.freeze

  LEVEL_CASES = { "junior" => TIME_ZONE_TEST, "senior" => CACHE_STAMPEDE, "principal_engineer" => MIGRATION_LOCK }.freeze

  def self.section(prompt)
    return GUIDED if prompt.include?(%("hint":))

    LEVEL_CASES.find { |level, _| prompt.include?("Skill level: #{level} ") }&.last || DUPLICATE_CHARGE
  end

  def self.with_case(sections, prompt) = prompt.include?(%("debugging": {)) ? sections.merge("debugging" => section(prompt)) : sections

  def self.judgment(prompt)
    raise "FakeService could not find the Debugging key in the judge prompt" unless prompt.include?(%("causal_chain"))

    { "status" => "keep", "reason" => "Each stage rules out one alternative before the decisive evidence arrives." }
  end
end
