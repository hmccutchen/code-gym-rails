# Design notes: docs/code-notes/app/models/concerns/debugging_stages.md
module DebuggingStages
  extend ActiveSupport::Concern

  def frozen_debugging_stages(section)
    return [] unless has_attribute?(:debugging_stages) && debugging_stages.is_a?(Hash)

    stages = debugging_stages[section.to_s]
    return [] unless stages.is_a?(Array)

    stages.take_while { |stage| stage.is_a?(Hash) && stage["answer"].is_a?(String) && stage["frozen_at"].is_a?(String) }
  end

  def frozen_debugging_stage_count(section) = frozen_debugging_stages(section).size
end
