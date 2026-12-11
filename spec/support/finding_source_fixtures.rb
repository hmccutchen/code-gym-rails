module FindingSourceFixtures
  SAMPLES = {
    "code_review" => {
      concept: "n_plus_one", criterion: "per_parent_association_query", field: "snippet",
      artifact: "orders.map { |order| order.customer.name }", answer: "The customer query runs only once.",
      finding: "The answer says `The customer query runs only once.` The access in `orders.map { |order| order.customer.name }` can issue one query per order."
    },
    "transaction_safety" => {
      concept: "transaction_safety", criterion: "committing_partial_writes", field: "snippet",
      artifact: "invoice.save!; audit.save!", answer: "Both writes roll back together.",
      finding: "You wrote `Both writes roll back together.` The operation `invoice.save!; audit.save!` can leave the first write committed."
    },
    "challenge" => {
      concept: "array_mutation_pitfalls", criterion: "mutating_caller_input", field: "question",
      artifact: "Return a sorted copy without changing the original array.", answer: "values.sort!",
      finding: "The requirement `Return a sorted copy without changing the original array.` conflicts with `values.sort!`, which changes the caller's array."
    },
    "plan_review" => {
      concept: "silent_behavior_change", criterion: "unrequested_behavior_change", field: "plan_excerpt",
      artifact: "Reject every empty invoice.", answer: "This preserves the existing behavior.",
      finding: "You wrote `This preserves the existing behavior.` The step `Reject every empty invoice.` introduces an unrequested behavior change."
    },
    "system_design" => {
      concept: "failure_recovery", criterion: "unhandled_stated_failure", field: "constraints", quote: "may repeat a delivered event",
      artifact: [ "The courier service may repeat a delivered event.", "Each parcel scan must reach the customer within a minute." ],
      section: { "support_mode" => "independent", "functional_requirements" => [ "Record each parcel scan.", "Text the customer once per scan." ] },
      answer: "Every incoming event sends one text message.",
      finding: "Your design says `Every incoming event sends one text message.` The constraint `may repeat a delivered event` means a repeated event texts the customer twice."
    },
    "debugging" => {
      concept: "duplicate_side_effect", criterion: "repeat_not_ruled_out", field: "symptom", quote: "two successful charges of $38.00, 31 seconds apart",
      artifact: "Order 4471 shows two successful charges of $38.00, 31 seconds apart, with the same card and different charge ids.",
      section: { "support_mode" => "independent", "answer_key" => { "causes" => [ "SENTINEL-KEY" ] } },
      answer: "The customer must have pressed the pay button twice.",
      finding: "You wrote `The customer must have pressed the pay button twice.` The symptom `two successful charges of $38.00, 31 seconds apart` calls for checking whether one charge ran twice first."
    }
  }.freeze

  def contest_missed_claim(response, index: 1, section: "code_review")
    claim = ReviewObjection.claims_for(response, section).find { |entry| entry.index == index }
    expect(ReviewObjection.record(user: response.user, response_id: response.id, section: section,
      claim_token: claim.token, body: "The original answer addresses this point.")).to eq(:saved)
  end

  def finding_source_response(user, date: Date.current, kind: "code_review", historical: false, sample_key: kind)
    sample = SAMPLES.fetch(sample_key)
    section = { "concept" => sample[:concept], "pitched_at" => "mid_level", "question" => "Review the proposal against the stated requirements.",
      sample[:field] => sample[:artifact] }.merge(sample.fetch(:section, {}))
    answer = sample[:answer]
    review = { "rubric" => ReviewedSectionResults::RUBRIC_VERSION, "rating" => "developing",
      "missed" => [ "Give the variable a more descriptive name.", sample[:finding] ], "essential_gaps" => [ 1 ] }
    if historical && kind == "challenge"
      answer = "def sorted(values); values.sort!; end"
      review["missed"][1] = "Calling `values.sort!` mutates the input array in place."
    elsif !historical
      review["finding_source"] = { "criterion_version" => 1, "criterion" => sample[:criterion],
        "essential_index" => 1, "artifact_quote" => sample.fetch(:quote, sample[:artifact]), "answer_quote" => sample[:answer] }
    end
    exercise = user.daily_exercises.create!(date: date, generated_at: Time.current, section_order: [ kind ], problem_set: { kind => section })
    user.daily_responses.create!(date: date, submitted_at: Time.current, daily_exercise: exercise,
      answers: { kind => answer }, concept_tags: { kind => sample[:concept] },
      section_ratings: { kind => "right_level" }, ai_review: { kind => review })
  end
end
