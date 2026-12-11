# frozen_string_literal: true

require "digest"

class FindingCriterion
  VERSION = 1
  MAX_QUOTE = 240
  MAX_ARTIFACT = 4_000

  Entry = Data.define(:id, :kind, :concept, :artifact_field, :description, :addressed_feedback)

  ALL = [
    Entry.new("per_parent_association_query", "code_review", "n_plus_one", "snippet",
      "Trace how reading an unloaded association for each parent issues a query per parent as the collection grows.",
      "Your answer accounts for how the query count changes as more parent records are processed."),
    Entry.new("committing_partial_writes", "code_review", "transaction_safety", "snippet",
      "Trace which earlier write remains committed when a later dependent write fails outside a shared transaction.",
      "Your answer explains which change remains committed if the later write fails."),
    Entry.new("unrequested_behavior_change", "plan_review", "silent_behavior_change", "plan_excerpt",
      "Identify how the proposed change silently alters a previously required behavior and explain the consequence for callers.",
      "Your answer identifies the change in behavior and explains its consequence for callers."),
    Entry.new("mutating_caller_input", "challenge", "array_mutation_pitfalls", "question",
      "Implement the requested transformation while leaving the caller's array unchanged. The requirement must explicitly preserve the input.",
      "Your transformation preserves the caller’s original array."),
    Entry.new("requirement_without_owner", "system_design", "responsibility_assignment", "functional_requirements",
      "Name the part of the design that carries out each stated requirement, so that no requirement is left without a part responsible for it.",
      "Your design gives each stated requirement a part that is responsible for it."),
    Entry.new("unconnected_parts", "system_design", "component_interaction", "functional_requirements",
      "Trace how the parts pass work or data to each other to complete a stated requirement that no single part completes alone.",
      "Your design shows how the parts work together to complete the requirement."),
    Entry.new("undefined_boundary", "system_design", "interface_design", "functional_requirements",
      "Define what one part asks of another and what it gets back, including the information a stated requirement needs to cross that boundary.",
      "Your design defines what crosses between the parts, including what the requirement needs."),
    Entry.new("shared_state_without_owner", "system_design", "state_ownership", "functional_requirements",
      "Give one part ownership of data that more than one part changes to meet a stated requirement, and say how the other parts change it through that owner.",
      "Your design gives the shared data one owner and says how the other parts change it."),
    Entry.new("storage_misses_stated_need", "system_design", "persistence_choice", "constraints",
      "Choose where the data is kept so that it meets a stated constraint on how long it must last, how it is read, or what must survive a restart.",
      "Your choice of where to keep the data meets the stated constraint."),
    Entry.new("unhandled_stated_failure", "system_design", "failure_recovery", "constraints",
      "Trace what happens to work in progress when a stated failure occurs, such as a repeated delivery, a timeout or a service that is down, and say how the design recovers.",
      "Your design explains what happens when the stated failure occurs and how it recovers."),
    Entry.new("operating_limit_ignored", "system_design", "operational_constraints", "constraints",
      "Keep the design within a stated operating limit, such as a budget, the size of the team running it, or a rule about when it can be changed.",
      "Your design stays within the stated operating limit."),
    Entry.new("boundary_not_tested", "debugging", "timing_boundary", "symptom",
      "Name the time, date or ordering boundary the symptom sits on, and the observation that would show whether the failure follows that boundary.",
      "Your investigation names the boundary the symptom sits on and how to check whether the failure follows it."),
    Entry.new("repeat_not_ruled_out", "debugging", "duplicate_side_effect", "symptom",
      "Check whether one action ran twice, and name the observation that tells a repeated run apart from two separate requests.",
      "Your investigation checks whether one action ran twice and says how to tell a repeat from two separate requests."),
    Entry.new("simultaneous_miss_ignored", "debugging", "cache_stampede", "symptom",
      "Connect the timing in the symptom to many requests missing the same cached value at once, and name the observation that would show it.",
      "Your investigation connects the timing to many requests missing the same cached value and says what would show it."),
    Entry.new("waiting_not_traced", "debugging", "lock_contention", "symptom",
      "Trace which work waits on which lock or shared resource, and name the observation that would show the wait.",
      "Your investigation traces which work waits on which lock or shared resource and says what would show the wait."),
    Entry.new("config_source_unchecked", "debugging", "stale_configuration", "symptom",
      "Check which configuration value the failing process actually read, and when it read it, before blaming the code.",
      "Your investigation checks which configuration value the failing process read, and when, before blaming the code."),
    Entry.new("limit_not_measured", "debugging", "resource_exhaustion", "symptom",
      "Name the limited resource the symptom could be using up, such as memory, connections or disk, and how to measure it at the time of the failure.",
      "Your investigation names the limited resource that could be running out and how to measure it when the failure happens."),
    Entry.new("input_not_inspected", "debugging", "unexpected_input_shape", "symptom",
      "Inspect the actual input that reached the failing step and compare it with the shape the code expects.",
      "Your investigation inspects the input that reached the failing step and compares it with what the code expects."),
    Entry.new("dependency_not_isolated", "debugging", "dependency_failure", "symptom",
      "Separate a failure in a service this code calls from a failure in this code, using an observation taken where the two meet.",
      "Your investigation separates a failure in the called service from one in this code, using an observation where they meet.")
  ].freeze

  def self.find(id, version:)
    ALL.find { |entry| entry.id == id } if version.eql?(VERSION)
  end

  def self.for_kind(kind) = ALL.select { |entry| entry.kind == kind.to_s }

  def self.anchored?(section, criterion, quote)
    return false unless section.is_a?(Hash) && criterion && quote.is_a?(String) && quote == quote.strip && quote.size.between?(8, MAX_QUOTE)
    return false unless ExerciseSection.for(criterion.kind).finding_artifact?(section)

    items = artifact_items(section, criterion)
    return false unless items && items.join("\n").size <= MAX_ARTIFACT && quote.match?(/[[:alnum:]]/)

    holding = items.select { |item| item.include?(quote) }
    holding.one? && holding.first.index(quote) == holding.first.rindex(quote)
  end

  def self.artifact_text(section, criterion) = artifact_items(section, criterion)&.join("\n")

  def self.artifact_items(section, criterion)
    artifact = section[criterion.artifact_field]
    items = artifact.is_a?(Array) ? artifact : [ artifact ]
    items if items.any? && items.all?(String)
  end
  private_class_method :artifact_items

  def self.digest(section)
    Digest::SHA256.hexdigest(JSON.generate(canonical(section)))
  end

  def self.canonical(value)
    case value
    when Hash then value.sort.to_h.transform_values { |entry| canonical(entry) }
    when Array then value.map { |entry| canonical(entry) }
    else value
    end
  end
  private_class_method :canonical
end
