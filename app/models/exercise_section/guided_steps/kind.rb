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

  def guided_generation_guidance(config = guided_steps) = GuidedSteps::Generation.guidance(key, config)

  def guided_schema_fields = GuidedSteps::Generation.schema_fields(guided_steps)

  def guided_judge_task
    config = guided_steps
    how = config.choices ? "choosing an option or writing a short answer" : "writing a short answer"
    "Answer each step of the #{config.noun}, #{how}, then describe the whole #{config.noun} in your own words."
  end

  def guided_judge_line(config = guided_steps)
    rejected = [ ("an option is obviously wrong or absurd" if config.choices),
                 ("the steps add up to the whole #{config.noun} so the final synthesis needs no thought" unless config.step_order) ]
    choices = "Each choice step must offer one option that is defensible against #{config.fit_basis} and others a " \
              "reasonable engineer might pick that fit worse. " if config.choices
    "#{choices}Reject as reasoning_failure if #{rejected.compact.join(', or if ')}."
  end

  def guided_judge_guidance(config = guided_steps) = "#{guided_judge_line(config)} #{guided_edit_line}"

  def guided_edit_line
    fields = prose_fields.map { |field| field.tr("_", " ") }.to_sentence(words_connector: ", ", two_words_connector: " and ", last_word_connector: " and ")
    "When you edit, you may reword the #{fields}, keeping the teaching note to #{ExerciseSection::MAX_TEACHING_NOTE_LENGTH} " \
      "characters or fewer; never change a step or the synthesis. If an issue lies only in a step or the synthesis, keep or " \
      "reject the section; never send an edit with empty fields."
  end

  def guided_grading_sentence(config = guided_steps)
    synthesis = "The synthesis must describe the whole #{config.noun} in their own words."
    return synthesis unless config.choices

    "In a guided section, each keyed option is the sample #{config.noun}'s choice, not the only right answer: a different choice " \
      "is a miss only when the chosen option fails #{config.miss_basis}. #{synthesis}"
  end

  def judge_task_for(section) = ExerciseSection::SupportModes.guided?(section) ? guided_judge_task : judge_task

  def judge_guidance_for(section) = ExerciseSection::SupportModes.guided?(section) ? guided_judge_guidance : judge_guidance

  def visible(section, through: nil, answer: nil) = GuidedSteps.visible(super(section, through: through), answer, guided_steps)

  def scaffold_labels(section_data) = StructuredAnswer.steps(section_data) ? [] : super

  def answer_partial = "responses/answers/guided_kind"

  def samples_shown?(_section_data, _review) = true

  def arrange_guided_steps!(section, key: kept_planted_key(section), shuffle: ->(texts) { texts.shuffle })
    GuidedSteps.arrange!(section, guided_steps, shuffle: shuffle, key: key)
  end

  def guided_parts_refusal(section, support_mode)
    if guided_mode?(support_mode)
      "parts_unusable" if guided_unusable_reason(section)
    elsif GuidedSteps.provided?(section)
      "parts_unexpected"
    end
  end

  def guided_unusable_reason(section) = GuidedSteps.unusable_reason(section, guided_steps)

  private

  def kept_planted_key(section)
    planted = PlantedKey.read(section) if planted_key?
    planted.is_a?(Hash) ? planted : {}
  end

  def guided_mode?(support_mode) = support_mode == ExerciseSection::SupportModes::GUIDED

  def guided_answer_lines(section, answer) = GuidedSteps.answer_lines(section, answer, guided_steps)

  def reject_unusable_steps!(section, support_mode)
    case guided_parts_refusal(section, support_mode)
    when "parts_unusable"
      refuse!("parts_unusable", "Guided #{key} has no usable steps and synthesis: #{guided_unusable_reason(section)}")
    when "parts_unexpected" then refuse!("parts_unexpected", "Independent #{key} must not be broken into steps")
    end
  end

  def review_answer_lines(section, answer, rating)
    return answer_lines(answer, rating) unless ExerciseSection::SupportModes.guided?(section)

    "#{guided_answer_lines(section, answer)}\nTheir self-rating: #{rating.presence || '(none given)'}"
  end
end
