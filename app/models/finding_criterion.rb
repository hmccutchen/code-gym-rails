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
      "Your transformation preserves the caller’s original array.")
  ].freeze

  def self.find(id, version:)
    ALL.find { |entry| entry.id == id } if version.eql?(VERSION)
  end

  def self.for_kind(kind) = ALL.select { |entry| entry.kind == kind.to_s }

  def self.anchored?(section, criterion, quote)
    return false unless section.is_a?(Hash) && criterion && quote.is_a?(String) && quote == quote.strip && quote.size.between?(8, MAX_QUOTE)
    return false unless ExerciseSection.for(criterion.kind).finding_artifact?(section)

    artifact = section[criterion.artifact_field]
    artifact.is_a?(String) && artifact.size <= MAX_ARTIFACT && quote.match?(/[[:alnum:]]/) &&
      artifact.include?(quote) && artifact.index(quote) == artifact.rindex(quote)
  end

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
