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
    "title" => "Receipt delivery: a job per order or a sweep",
    "scenario" => "Checkout emails a receipt before it answers, and the mail provider sometimes takes two seconds to reply. " \
                  "Checkout must answer within 300 ms at peak, and every paid order must get its receipt even when the provider is down for an hour.",
    "question" => "Would you send receipts from a job per order or from a scheduled sweep, and why?",
    "options" => [
      "Enqueue a Solid Queue job for each paid order that retries until the provider is back",
      "Save a pending receipt with the order and send every pending receipt from a sweep that runs each five minutes"
    ],
    "parts" => [
      { "prompt" => "Checkout must answer within 300 ms at peak. What does that rule out for the request path?" },
      { "prompt" => "Every paid order must get its receipt, even when the provider is down for an hour. What does that require?" }
    ],
    "synthesis" => "Once both limits are met, weigh what each option costs you, such as how soon the receipt goes out and what the team " \
                   "has to watch, and state your decision in your own words.",
    "teaching_note" => "Both options meet both limits. Ask how soon each sends a receipt and what each leaves you to watch.",
    "concept" => "service_boundaries",
    "reference" => {
      "tagline" => "Both keep the mail provider off the request path; they differ in delay and in what you watch.",
      "explanation" => "A job per order sends within seconds and retries each failure on its own, but needs a retry window longer than an outage and an alert for a job that gives up. " \
                       "A sweep is one recurring task that resends whatever is still pending, at the cost of receipts arriving up to five minutes late.",
      "tradeoffs" => [
        "A job sends sooner; a sweep can hold a receipt for up to five minutes",
        "A job can run out of retries and needs an alert; a sweep keeps trying every pending receipt",
        "After an hour-long outage a sweep sends the whole backlog at once, which can hit the provider's rate limit"
      ],
      "senior_lens" => "A senior engineer asks how soon the customer needs the receipt, and which failure the team would rather watch for.",
      "diagram" => ""
    }
  }.freeze

  def self.section(prompt) = FakeService.asks_for_steps?(prompt, "architecture") ? GUIDED : INDEPENDENT
end
