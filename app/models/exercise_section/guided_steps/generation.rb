# Design notes: docs/code-notes/app/models/exercise_section/guided_steps/generation.md
module ExerciseSection::GuidedSteps::Generation
  WRITTEN_STEP = '{ "prompt": "string — a written step" }'.freeze
  CHOICE_STEP = '{ "prompt": "string — a choice step", "best_option": "string", "other_options": ["string"], "why": "string — hidden" }'.freeze

  def self.guidance(kind_key, config)
    <<~TEXT.chomp
      - This #{kind_key} section is GUIDED: "parts" breaks the #{config.noun} into #{range(config.part_count)} steps#{steps_basis(config)}
      #{step_shape_line(config)}
      - "synthesis" asks the learner to describe the whole #{config.noun} in their own words.#{synthesis_rule(config)}
      #{length_line(config)}#{order_line(config)}
    TEXT
  end

  def self.schema_fields(config)
    steps = config.step_order&.map { |role| role.choice ? CHOICE_STEP : WRITTEN_STEP } || [ (CHOICE_STEP if config.choices), WRITTEN_STEP ].compact
    %("parts": [\n  #{steps.join(",\n  ")}\n],\n"synthesis": "string — asks for the whole #{config.noun} in their own words",)
      .prepend("\n").gsub("\n", "\n    ")
  end

  def self.steps_basis(config)
    return " in a fixed order, set out below." if config.step_order

    " chosen to fit this exercise, such as #{config.step_examples}. " \
      "#{config.choices ? 'Each step is either a choice or a short written answer.' : 'Each step is a short written answer.'}"
  end

  def self.synthesis_rule(config)
    " The steps must not add up to the full #{config.noun}, so the synthesis still takes thought." unless config.step_order
  end

  def self.step_shape_line(config)
    return %(- A step has "prompt" alone.) unless config.choices

    %(- A choice step has "prompt", "best_option" (the option that fits #{config.fit_basis} best), "other_options" ) +
      %((#{range(config.other_option_count)} options a reasonable engineer might pick that fit worse, never obviously wrong) ) +
      %(and "why" (hidden grading data: why the best option fits). A written step has "prompt" alone.)
  end

  def self.length_line(config)
    short = "#{config.short_text_target} characters or fewer"
    return %(- Keep "synthesis" and each step's "prompt" to #{short}.) unless config.choices

    %(- Keep "synthesis" and each step's "prompt", "best_option" and each of its "other_options" to #{short}, ) +
      %(and each "why" to #{config.key_text_length} characters or fewer.)
  end

  def self.order_line(config)
    order = config.step_order
    return unless order

    steps = order.each_with_index.map do |role, index|
      what = role.choice ? "a choice about #{role.asks}" : "a written step asking #{role.asks}"
      "Step #{index + 1} is #{what}#{"; #{role.rule}" if role.rule}."
    end
    "\n- Write the #{order.size} steps in this order. #{steps.join(' ')}"
  end

  def self.range(count) = ExerciseSection::GuidedSteps.range(count)
  private_class_method :steps_basis, :synthesis_rule, :step_shape_line, :length_line, :order_line, :range
end
