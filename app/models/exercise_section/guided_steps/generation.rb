# Design notes: docs/code-notes/app/models/exercise_section/guided_steps/generation.md
module ExerciseSection::GuidedSteps::Generation
  def self.guidance(kind_key, config)
    <<~TEXT.chomp
      - This #{kind_key} section is GUIDED: "parts" breaks the #{config.noun} into #{range(config.part_count)} steps chosen to fit this exercise, such as #{config.step_examples}. #{config.choices ? 'Each step is either a choice or a short written answer.' : 'Each step is a short written answer.'}
      #{step_shape_line(config)}
      - "synthesis" asks the learner to describe the whole #{config.noun} in their own words. The steps must not add up to the full #{config.noun}, so the synthesis still takes thought.
      #{length_line(config)}
    TEXT
  end

  def self.schema_fields(config)
    choice_step = '{ "prompt": "string — a choice step", "best_option": "string", "other_options": ["string"], "why": "string — hidden" },'
    <<~FIELDS.chomp.prepend("\n").gsub("\n", "\n    ")
      "parts": [#{"\n  #{choice_step}" if config.choices}
        { "prompt": "string — a written step" }
      ],
      "synthesis": "string — asks for the whole #{config.noun} in their own words",
    FIELDS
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

  def self.range(count) = ExerciseSection::GuidedSteps.range(count)
  private_class_method :step_shape_line, :length_line, :range
end
