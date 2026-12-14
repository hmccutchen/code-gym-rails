module FakeService::Pattern
  INDEPENDENT = {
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
  }.freeze

  GUIDED = {
    "title" => "Service Object",
    "why" => "Keeps a multi-step business operation out of the model and controller so it can be tested and reused on its own.",
    "question" => "How would you move the signup steps out of the controller, and how would the controller and a background job call them?",
    "scenario" => "account signup that creates a user, starts a trial subscription and sends a welcome email",
    "parts" => [
      {
        "prompt" => "Where should the signup steps live?",
        "best_option" => "One SignupService class with a single public call method.",
        "other_options" => [ "A before_save callback on the User model.", "A concern included into the controller." ],
        "why" => "One object owns the whole operation, so a controller and a job can both call it, and a test needs no request or save hook."
      },
      {
        "prompt" => "What should the service hand back to its caller?",
        "best_option" => "A result saying whether signup worked, with the user or the errors.",
        "other_options" => [ "Nothing; it raises on any failure." ],
        "why" => "Both callers branch on success, and a result lets them do it without rescuing exceptions."
      },
      { "prompt" => "Which step would you test first, and what would the test check?" }
    ],
    "synthesis" => "Describe the whole design in your own words: the object, how each caller uses it, and what it returns.",
    "teaching_note" => "Count how many callers need the same three steps, and what each needs to know afterwards.",
    "concept" => "service_objects",
    "diagram" => ""
  }.freeze

  def self.section(prompt) = FakeService.asks_for_steps?(prompt, "pattern") ? GUIDED : INDEPENDENT
end
