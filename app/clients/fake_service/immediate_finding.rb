module FakeService::ImmediateFinding
  Example = Data.define(:task, :quote, :hidden) do
    def initialize(task:, quote:, hidden: {}) = super
  end

  EXAMPLES = {
    "per_parent_association_query" => Example.new({
      "question" => "Vendor associations start unloaded. As this report gains line items, how does its database work change? Cite the operation and propose a fix.",
      "snippet" => "line_items.sum { |item| item.vendor.charges.count }"
    }, "item.vendor.charges.count"),
    "committing_partial_writes" => Example.new({
      "question" => "No outer transaction wraps this job. If the receipt update fails, what can the next worker observe, and how would you preserve consistency?",
      "snippet" => "cart_items.each(&:save!)\nreceipt.update!(sent: true)"
    }, "cart_items.each(&:save!)"),
    "unrequested_behavior_change" => Example.new({
      "question" => "Compare the migration plan with the existing API contract. What change would you request before approving it, and which callers would it affect?",
      "plan_excerpt" => "The old endpoint promises a successful empty response when a transfer has no entries. The new endpoint will reject all blank transfers during migration."
    }, "reject all blank transfers"),
    "mutating_caller_input" => Example.new({
      "question" => "Group the numbers into consecutive pairs without modifying the provided array. Keep a final unpaired number in a group of its own."
    }, "without modifying the provided array"),
    "unhandled_stated_failure" => Example.new({
      "scenario" => "Lab freezers report their temperature every minute, and the on-call engineer is paged when one warms up.",
      "functional_requirements" => [ "Page the on-call engineer when a freezer warms past its limit.", "Page once per incident." ],
      "constraints" => [ "The sensor gateway resends a reading it has not seen acknowledged.", "A page must go out within two minutes." ],
      "question" => "Design how the alert service handles each reading, from arrival to page."
    }, "resends a reading it has not seen acknowledged",
      { "answer_key" => { "reference_design" => "Record each reading's id before paging, so a resent reading finds its id and pages no one." } })
  }.freeze

  def self.problem_set(prompt)
    criterion = FindingCriterion::ALL.find { |entry| prompt.include?("Ask one focused question requiring this reasoning: #{entry.description}\n") }
    sample = EXAMPLES[criterion.id] if criterion
    sample ? { criterion.kind => sample.task.merge(sample.hidden, "concept" => criterion.concept) } : {}
  end

  def self.grade(prompt)
    identity = JSON.parse(prompt.lines.fetch(1).delete_prefix(FindingTargetPrompt::IDENTITY_LINE))
    { FindingTargetGrade::RESULT => identity.merge("outcome" => "insufficient_evidence") }
  end

  def self.judgment(prompt)
    task = JSON.parse(prompt).fetch("proposed_exercise")
    match = EXAMPLES.find { |_, sample| sample.task == task }
    return { "status" => "reject" } unless match

    id, sample = match
    { "status" => "keep", "criterion" => id, "artifact_quote" => sample.quote }
  end
end
