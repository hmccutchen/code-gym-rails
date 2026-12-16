# Extended into CodeReview, so each method answers as the kind's own class method (code_review.md).
module ExerciseSection::CodeReview::Generation
  Kind = ExerciseSection::CodeReview

  IMPROVED_CODE_FILES_LINE = "This section shows several files, so start each changed file's part with a line " \
                             "\"File: <path>\", the path exactly as shown above, and leave out a file the fix doesn't change."

  # A RealSource excerpt's own instruction replaces the mode's toy line.
  def generation_guidance(vocabulary:, label:, mode: nil, artifact: nil, test_framework: nil, source: nil, rung: nil,
                          file_range: 1..1, code_style: nil, gotcha: nil, pr_review_target: nil, support_mode: nil, **)
    if ingest_variant?(mode: mode)
      guided = Kind::PrReview::Guided.guidance(pr_review_target) if guided_mode?(support_mode)
      return [ Kind::PrReview::Generation.guidance(vocabulary: vocabulary, target: pr_review_target), guided ].compact.join("\n")
    end
    return Kind::BugHunt::Prompt.guidance(gotcha: gotcha, rung: rung, vocabulary: vocabulary) if Kind::BugHunt.mode?(mode)

    vocabulary_line = "- Choose the code_review concept from this vocabulary, exactly one: #{vocabulary.join(", ")}"
    guided = guided_generation_guidance(steps_for(file_range: file_range)) if guided_mode?(support_mode)
    if multi_file_range?(file_range)
      return Kind::MultiFile.guidance(file_range: file_range, label: label, mode: mode, artifact: artifact, test_framework: test_framework,
                                      rung: rung, code_style: code_style, vocabulary: vocabulary,
                                      shared_lines: [ vocabulary_line, Kind::MultiFile::HIDDEN_KEY_LINE ], guided: guided)
    end

    [ source ? source.instruction : content_instruction(label, mode, artifact, test_framework), vocabulary_line, Kind::HIDDEN_KEY_LINE,
      guided ].compact.join("\n")
  end

  # Keep the snippet's language out of here: the instruction line above is its one authoritative statement.
  def schema_fragment(label:, file_range: 1..1, mode: nil, support_mode: nil, **)
    if ingest_variant?(mode: mode)
      return Kind::PrReview::Generation.schema_fragment(guided_fields: (Kind::PrReview::Guided.schema_fields if guided_mode?(support_mode)))
    end
    return Kind::BugHunt::Prompt.schema_fragment if Kind::BugHunt.mode?(mode)
    if multi_file_range?(file_range)
      return Kind::MultiFile.schema_fragment(file_range: file_range, answer_key: Kind::MultiFile::ANSWER_KEY_SCHEMA,
                                             guided_fields: (guided_schema_fields if guided_mode?(support_mode)))
    end

    <<~SCHEMA.chomp
      "code_review": {
          "question": "string — what to find/fix",
          "snippet":  "string — ~10-15 lines, matching the code_review snippet instruction above",
          "teaching_note": "string — 1-2 sentence hint toward the key insight, never the answer",
          "concept": "string — exactly one concept from the provided vocabulary",
          "scenario": "string — the concrete business-domain framing, e.g. 'inventory restocking service'",
          "diagram":  "string — Mermaid source showing the structure this snippet describes, or an empty string if no diagram would help",#{guided_schema_fields if guided_mode?(support_mode)}
          #{Kind::ANSWER_KEY_SCHEMA}
        }
    SCHEMA
  end

  def grading_note(section:, answer:)
    return Kind::BugHunt::Prompt::GRADING_NOTE if bug_hunt?(section)
    return "#{Kind::MultiFile::GRADING_NOTE}#{guided_grading_line(section)}" if files(section).any?

    "Main point: the one planted issue — the defect in the snippet, the smell in the test file, or the flaw in the migration.\n" \
    "Essential pieces: why it is a problem in this code, and a fix that would work as written.#{guided_grading_line(section)}"
  end

  def improved_code_instruction(section:, answered:)
    [ super, (IMPROVED_CODE_FILES_LINE if files(section).any?) ].compact.join(". ")
  end

  private

  def content_instruction(label, mode, artifact, test_framework)
    case mode
    when :test_file
      "- The code_review snippet must be #{test_framework} #{label} test file — a realistic test file exhibiting one real test smell, same question shape (\"what's the issue here, and how would you fix it\")."
    when :schema_review
      "- The code_review snippet must be #{artifact}, ~10-15 lines, containing one planted data-modeling flaw. Same question shape as any other code_review (\"what's the issue here, and how would you fix it\") — the engineer reviews the proposed change, not prose about it."
    else
      "- The code_review snippet must be realistic #{label} code — not toy examples."
    end
  end
end
