# Design notes: docs/code-notes/app/models/exercise_section/guided_steps/kind.md
module ExerciseSection::GuidedSteps::Kind
  include StructuredAnswer::Kind

  GuidedSteps = ExerciseSection::GuidedSteps

  # Returns the kind's GuidedSteps::Config: its step counts, text limits, whether steps may be choices, and its wording.
  def guided_steps
    raise NotImplementedError, "#{self} must name its guided steps"
  end

  def written_part_limit(_section_data = nil) = guided_steps.max_written_length

  def answer_in_words(value, section_data = nil)
    answer = answer_for(value, section_data)
    answer && (GuidedSteps.in_words(section_data, answer) || answer)
  end

  def guided_generation_guidance = GuidedSteps::Generation.guidance(key, guided_steps)

  def guided_schema_fields = GuidedSteps::Generation.schema_fields(guided_steps)

  def guided_judge_task
    config = guided_steps
    how = config.choices ? "choosing an option or writing a short answer" : "writing a short answer"
    "Answer each step of the #{config.noun}, #{how}, then describe the whole #{config.noun} in your own words."
  end

  def guided_judge_line
    config = guided_steps
    synthesis = "the steps add up to the whole #{config.noun} so the final synthesis needs no thought."
    return "Reject as reasoning_failure if #{synthesis}" unless config.choices

    "Each choice step must offer one option that is defensible against #{config.fit_basis} and others a " \
      "reasonable engineer might pick that fit worse. Reject as reasoning_failure if an option is obviously wrong or absurd, or if #{synthesis}"
  end

  def guided_grading_sentence
    config = guided_steps
    synthesis = "The synthesis must describe the whole #{config.noun} in their own words."
    return synthesis unless config.choices

    "In a guided section, each keyed option is the sample #{config.noun}'s choice, not the only right answer: a different choice " \
      "is a miss only when the chosen option fails #{config.miss_basis}. #{synthesis}"
  end

  def arrange_guided_steps!(section, shuffle: ->(texts) { texts.shuffle })
    GuidedSteps.arrange!(section, guided_steps, shuffle: shuffle)
  end

  def guided_parts_refusal(section, support_mode)
    if support_mode == ExerciseSection::SupportModes::GUIDED
      "parts_unusable" unless GuidedSteps.usable?(section, guided_steps)
    elsif GuidedSteps.provided?(section)
      "parts_unexpected"
    end
  end

  private

  def guided_answer_lines(section, answer) = GuidedSteps.answer_lines(section, answer, guided_steps)
end
