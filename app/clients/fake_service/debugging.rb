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

  def self.section(prompt) = prompt.include?("Skill level: junior") ? TIME_ZONE_TEST : DUPLICATE_CHARGE

  def self.with_case(sections, prompt) = prompt.include?(%("debugging": {)) ? sections.merge("debugging" => section(prompt)) : sections

  def self.judgment(prompt)
    raise "FakeService could not find the Debugging key in the judge prompt" unless prompt.include?(%("causal_chain"))

    { "status" => "keep", "reason" => "Each stage rules out one alternative before the decisive evidence arrives." }
  end
end
