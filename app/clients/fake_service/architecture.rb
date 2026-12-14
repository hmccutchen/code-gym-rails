module FakeService::Architecture
  INDEPENDENT = {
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
  }.freeze

  GUIDED = {
    "title" => "Synchronous or async receipt emails",
    "scenario" => "Checkout emails a receipt before it answers, and the mail provider sometimes takes two seconds to reply. " \
                  "Checkout must answer within 300 ms at peak, and every paid order must get its receipt even when the provider is down for an hour.",
    "question" => "Would you keep receipt delivery in the request or move it to a background job, and why?",
    "options" => [ "Keep it in the request, with a 250 ms timeout", "Move it to a background job via Solid Queue" ],
    "parts" => [
      { "prompt" => "Checkout must answer within 300 ms at peak. What does that rule out for the request path?" },
      { "prompt" => "Every paid order must get its receipt, even when the provider is down for an hour. What does that require?" }
    ],
    "synthesis" => "Weigh the two options against both constraints and state your decision in your own words.",
    "teaching_note" => "Ask what each option does in the hour the mail provider is down.",
    "concept" => "service_boundaries",
    "reference" => {
      "tagline" => "Move slow, non-critical work off the request path.",
      "explanation" => "A background job keeps checkout fast and retries delivery until the provider is back, at the cost of a failure path to watch.",
      "tradeoffs" => [
        "Checkout no longer waits on the mail provider",
        "A failed delivery needs retries and an alert instead of an error page"
      ],
      "senior_lens" => "A senior engineer asks what the customer must see before the response returns, and what can safely happen a minute later.",
      "diagram" => ""
    }
  }.freeze

  def self.section(prompt) = FakeService.asks_for_steps?(prompt, "architecture") ? GUIDED : INDEPENDENT
end
