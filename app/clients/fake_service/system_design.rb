module FakeService::SystemDesign
  INDEPENDENT = {
    "title" => "Invoice-paid webhooks",
    "scenario" => "A billing provider calls our webhook each time a customer pays an invoice. We mark the invoice paid and email a receipt.",
    "functional_requirements" => [
      "Mark the invoice paid when the provider reports a payment.",
      "Send the customer exactly one receipt email per paid invoice."
    ],
    "constraints" => [
      "The provider delivers each event at least once and may send the same event again.",
      "The provider retries a failed delivery for up to 24 hours."
    ],
    "question" => "Design how the webhook handles each payment event from arrival to receipt email.",
    "teaching_note" => "Ask what happens when the same event arrives twice, a minute or a day apart.",
    "concept" => "failure_recovery",
    "answer_key" => {
      "reference_design" => "The webhook endpoint verifies the event and records its event id in a table with a unique index before " \
                            "doing anything else. A background job marks the invoice paid and sends the receipt, and it records " \
                            "that the receipt was sent in the same transaction as the invoice update. A repeated event finds its id " \
                            "already recorded and returns success without enqueuing work, so the provider stops retrying.",
      "key_decisions" => [
        "Record each event id under a unique index, because delivery is at least once.",
        "Answer the provider quickly and do the work in a job, because a slow reply triggers a retry."
      ]
    }
  }.freeze

  GUIDED = {
    "title" => "Office lunch-order board",
    "scenario" => "About 40 people in one office order lunch from a shared board each morning. Orders close at 11:00, and one person phones the restaurant.",
    "functional_requirements" => [
      "Each person adds, changes or removes their own order before 11:00.",
      "At 11:00 the person phoning the restaurant sees the full list of orders."
    ],
    "constraints" => [
      "Orders close at exactly 11:00, and nothing may change after that.",
      "Only the person who placed an order may change it."
    ],
    "question" => "Design the parts of the lunch-order board and how they work together.",
    "parts" => [
      {
        "prompt" => "Which part should decide that orders are closed?",
        "best_option" => "The server checks the time on every change and refuses changes after 11:00.",
        "other_options" => [ "Each person's browser hides the form after 11:00." ],
        "why" => "Only the server sees every change, so it is the one place the 11:00 rule cannot be skipped."
      },
      {
        "prompt" => "Where should each order be stored, and who may change it?",
        "best_option" => "One orders table, with each order linked to the person who placed it.",
        "other_options" => [ "One shared text document everyone edits.", "A separate list kept by the person who phones." ],
        "why" => "Linking each order to its owner lets the server enforce that only that person changes it."
      },
      { "prompt" => "What does the person phoning the restaurant see at 11:00, and where does it come from?" }
    ],
    "synthesis" => "Describe the whole board in your own words: its parts, what each one owns, and what happens at 11:00.",
    "teaching_note" => "Think about which part can be trusted to enforce the 11:00 rule.",
    "concept" => "responsibility_assignment",
    "answer_key" => {
      "reference_design" => "A small web app with one orders table, each row linked to the person who placed it. The server checks " \
                            "the time on every change and refuses changes after 11:00, and it refuses a change from anyone but the " \
                            "order's owner. At 11:00 the phoning person opens a read-only list built from the same table.",
      "key_decisions" => [ "The server owns the 11:00 rule, because a browser can be bypassed." ]
    }
  }.freeze

  def self.section(prompt) = FakeService.asks_for_steps?(prompt, "system_design") ? GUIDED : INDEPENDENT
end
