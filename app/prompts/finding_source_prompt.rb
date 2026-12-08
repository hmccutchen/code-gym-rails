class FindingSourcePrompt
  def self.render(key, data)
    choices = FindingCriterion.for_kind(key).select { |criterion| criterion.concept == data["concept"] }
    definitions = choices.map { |criterion| "#{criterion.id}: #{criterion.description} Cite the public #{criterion.artifact_field}." }
    <<~PROMPT
      For this review only, report an optional "finding_source". Choose null unless exactly one essential miss demonstrates a listed criterion. Never count the concept label, a hidden key or a possible omission as evidence by itself.
      #{definitions.join("\n")}
      Use {"criterion_version":#{FindingCriterion::VERSION},"criterion":"listed identifier","essential_index":0,"artifact_quote":"verbatim public artifact excerpt","answer_quote":"verbatim learner answer excerpt"} only for a supported discrepancy. Use the actual zero-based index into the original missed list. Quote each excerpt intact in that missed entry and explain the discrepancy. Each excerpt must identify one location, be 8–#{FindingSource::MAX_QUOTE} characters, and come from this section. The entire missed entry must fit #{FindingSource::MAX_FINDING} characters. If this changes the grade or requires inventing evidence, return null.
    PROMPT
  end
end
