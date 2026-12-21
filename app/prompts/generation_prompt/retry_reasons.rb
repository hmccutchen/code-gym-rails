# Design notes: docs/code-notes/app/prompts/generation_prompt/retry_reasons.md
module GenerationPrompt::RetryReasons
  def self.guided_parts_unusable(config)
    too_long = config.choices ? "or a step, an option" : "a step offered options to choose from, or a step"
    why = %(, or a choice's hidden "why" ran past #{config.key_text_length} characters) if config.choices
    "its steps or synthesis were missing or unusable, it had the wrong number of steps, #{step_order_clause(config.step_order)}" \
      "#{too_long} or the synthesis ran past #{config.short_text_length} characters#{why}."
  end

  def self.step_order_clause(order)
    return unless order

    numbers = ->(roles) { roles.map { |role| order.index(role) + 1 }.to_sentence(two_words_connector: " or ", last_word_connector: " or ") }
    written, chosen = order.reject(&:choice), order.select(&:choice)
    [ ("step #{numbers.call(written)} offered options" if written.any?), ("step #{numbers.call(chosen)} offered none" if chosen.any?) ]
      .compact.join(" or ") + ", "
  end
  private_class_method :step_order_clause

  PrReview = ExerciseSection::CodeReview::PrReview

  def self.unusable(limit) = "was blank, was not text, ran past #{limit} characters, or held a line break or another control character."

  def self.fields(names) = names.map { |name| %("#{name}") }.to_sentence(last_word_connector: " and ")

  PR_REVIEW_FAILURE_LINES = {
    "pr_review_artifact_invalid" => {
      "unexpected_field" => "it returned a field the schema does not show.",
      "scenario_unusable" => "its scenario #{unusable(PrReview::MAX_SCENARIO_LENGTH)}",
      "question_unusable" => "its question #{unusable(PrReview::MAX_QUESTION_LENGTH)}",
      "concept_unusable" => "its concept #{unusable(PrReview::MAX_REQUIREMENT_LENGTH)}",
      "requirements_unusable" => "it did not give #{PrReview::REQUIREMENT_COUNT.min} to #{PrReview::REQUIREMENT_COUNT.max} requirements, " \
                                 "or a requirement #{unusable(PrReview::MAX_REQUIREMENT_LENGTH)}",
      "files_invalid" => "a file path was not #{PrReview::PATH_RULE}, or a file's code was not valid Ruby."
    },
    "pr_review_key_invalid" => {
      "key_fields_wrong" => "its answer_key did not hold exactly #{fields(PrReview::KEY_FIELDS)}.",
      "case_mismatch" => %(its answer_key "case" was not the private target the instructions named.),
      "reason_unusable" => "its answer_key reason #{unusable(PrReview::MAX_REASON_LENGTH)}",
      "evidence_count_wrong" => "its answer_key evidence did not hold #{PrReview::EVIDENCE_COUNT.min} to #{PrReview::EVIDENCE_COUNT.max} entries.",
      "evidence_entry_malformed" => "an evidence entry did not hold exactly #{fields(PrReview::EVIDENCE_FIELDS)}.",
      "evidence_quote_unusable" => "an evidence quote #{unusable(PrReview::MAX_QUOTE_LENGTH)}",
      "evidence_path_unknown" => "an evidence path was not one of its file paths exactly as given.",
      "evidence_quote_unresolved" => "an evidence quote was not one whole line of its file's code that appears only once there.",
      "evidence_repeated" => "two evidence entries quoted the same line.",
      "behavior_fields_wrong" => "its behavior record did not hold exactly #{fields(PrReview::BEHAVIOR_FIELDS)}.",
      "behavior_requirement_invalid" => %(its behavior "requirement" was not a whole number from 1 to the number of requirements.),
      "behavior_outcome_unusable" => "a behavior result #{unusable(PrReview::MAX_OUTCOME_LENGTH)}",
      "behavior_case_mismatch" => "its behavior record did not fit the private target: no blocker needs requirement 1 with matching results, " \
                                  "and a blocker needs different results."
    }
  }.flat_map { |code, lines| lines.map { |failure, line| [ ProviderError::UnusableSectionError.retry_cause("code_review.#{code}", failure), line ] } }
   .to_h.freeze

  private_class_method :unusable, :fields

  LINES = {
    "scope_mismatch" => "answering it correctly did not need the tagged concept, or the question asked for something the concept does not cover.",
    "unstated_prerequisite" => "solving it needed important knowledge that was neither the tagged concept nor given in the problem.",
    "underdetermined" => "information needed for a defensible answer was missing from it.",
    "reasoning_failure" => "its wording gave away where the problem was or what the solution is, or made the task impossible as set.",
    "code_review.snippet_missing" => "it had no code snippet.",
    "code_review.snippet_too_long" => "its code snippet ran past #{ExerciseSection::CodeReview::MAX_SNIPPET_LINES} lines.",
    "code_review.file_count_wrong" => "it had the wrong number of files, or a single code snippet where files were asked for.",
    "code_review.file_incomplete" => "one of its files had a path without code, code without a path, or a field of the wrong type.",
    "code_review.file_too_long" => "one of its files ran past #{ExerciseSection::CodeReview::MAX_FILE_LINES} lines, " \
                                   "or all of them past #{ExerciseSection::CodeReview::MAX_SNIPPET_LINES}.",
    "code_review.path_invalid" => "one of its file paths ran past #{ExerciseSection::CodeReview::MAX_PATH_LENGTH} characters or " \
                                  "held a line break or another control character, or two of its files had the same path.",
    "code_review.changed_lines_unresolved" => "none of its quoted changed lines matched exactly one line of its file.",
    "code_review.pr_review_steps_mismatch" => ExerciseSection::CodeReview::PrReview::Guided::FIXED_OPTIONS.map { |name, phrase|
      %(step #{ExerciseSection::CodeReview::PrReview::Guided.step_number(name)} did not offer "#{phrase}")
    }.join(" or ") + " exactly once, word for word, or offered it as the best option when something blocked merging, " \
                     "or not as the best option when nothing did.",
    "code_review.pr_review_changed_lines_unresolved" => "at least one quoted changed line did not match exactly one line of its file.",
    **PR_REVIEW_FAILURE_LINES,
    "code_review.purpose_missing" => "it had no purpose line, or its purpose ran over more than one line.",
    "code_review.purpose_too_long" => "its purpose line ran past #{ExerciseSection::CodeReview::BugHunt::MAX_PURPOSE_LENGTH} characters.",
    "code_review.bug_hunt_too_long" => "its code snippet ran past #{ExerciseSection::CodeReview::BugHunt::MAX_LINES} lines.",
    "code_review.output_shown" => "its code showed a result in a comment, and a bug hunt never shows output.",
    "code_review.parts_unusable" => guided_parts_unusable(ExerciseSection::CodeReview.guided_steps),
    "code_review.parts_unexpected" => "it broke the review into steps, and this section asks the engineer to do that.",
    "security_review.snippet_missing" => "it had no code snippet.",
    "security_review.snippet_too_long" => "its code snippet ran past #{ExerciseSection::SecurityReview::MAX_SNIPPET_LINES} lines.",
    "parsons_problem.blocks_missing" => "its blocks list was missing, was not a list, was empty, or held a blank or non-text block.",
    "parsons_problem.blocks_count" => "it did not have #{ExerciseSection::ParsonsProblem::BLOCK_COUNT.min} to " \
                                      "#{ExerciseSection::ParsonsProblem::BLOCK_COUNT.max} blocks.",
    "design_comparison.piece_missing" => "one of its two pieces of code was missing.",
    "design_comparison.piece_too_long" => "one of its two pieces of code ran past #{ExerciseSection::DesignComparison::MAX_PIECE_LINES} lines.",
    "design_comparison.answer_key_incomplete" => "its answer_key was missing one of its fields.",
    "pseudocode_to_code.problem_statement_missing" => "it had no problem statement to plan against.",
    "ambiguity_hunt.planted_ambiguities_missing" => "it listed no planted ambiguities.",
    "pattern.parts_unusable" => guided_parts_unusable(ExerciseSection::Pattern.guided_steps),
    "pattern.parts_unexpected" => "it broke the design into steps, and this section asks the engineer to do that.",
    "architecture.parts_unusable" => guided_parts_unusable(ExerciseSection::Architecture.guided_steps),
    "architecture.parts_unexpected" => "it broke the decision into steps, and this section asks the engineer to do that.",
    "system_design.requirements_unusable" => "it did not list #{ExerciseSection::SystemDesign::REQUIREMENT_COUNT.min} to " \
                                             "#{ExerciseSection::SystemDesign::REQUIREMENT_COUNT.max} usable functional requirements, or one " \
                                             "ran past #{ExerciseSection::SystemDesign::MAX_SHORT_TEXT_LENGTH} characters.",
    "system_design.constraints_unusable" => "it did not list #{ExerciseSection::SystemDesign::CONSTRAINT_COUNT.min} to " \
                                            "#{ExerciseSection::SystemDesign::CONSTRAINT_COUNT.max} usable constraints, or one " \
                                            "ran past #{ExerciseSection::SystemDesign::MAX_SHORT_TEXT_LENGTH} characters.",
    "system_design.parts_unusable" => guided_parts_unusable(ExerciseSection::SystemDesign.guided_steps),
    "system_design.parts_unexpected" => "it broke the design into steps, and this section asks the engineer to do that.",
    "system_design.answer_key_incomplete" => "its answer_key had no usable reference design, or its reference design " \
                                             "ran past #{PlantedKey::MAX_LENGTH} characters.",
    "debugging.symptom_unusable" => "it had no usable symptom, or its symptom ran past " \
                                    "#{ExerciseSection::Debugging::MAX_EVIDENCE_LENGTH} characters.",
    "debugging.stages_unusable" => "it had no usable stage 1 question, or it did not have #{ExerciseSection::Debugging::Stages::HIDDEN_COUNT.min} to " \
                                   "#{ExerciseSection::Debugging::Stages::HIDDEN_COUNT.max} usable later stages, each with evidence and a prompt, or, " \
                                   "where the section asks for hints, a stage lacked a usable hint of at most " \
                                   "#{ExerciseSection::Debugging::Guided::MAX_HINT_LENGTH} characters.",
    "debugging.answer_key_incomplete" => "its answer_key lacked usable causes, a causal chain, alternatives or discriminating observations.",
    "debugging.incoherent_chain" => "its causal chain did not lead step by step from the cause to the symptom, or a step contradicted the evidence.",
    "debugging.no_plausible_alternative" => "none of its alternatives was a cause an engineer would reasonably suspect from the symptom alone.",
    "debugging.unsolvable" => "even with every stage's evidence, an engineer at this level could not tell the real cause from the alternatives.",
    "debugging.evidence_out_of_order" => "a stage showed evidence that only made sense after a later stage, the deciding evidence came in stage 1, " \
                                         "or a later stage's hint pointed at the cause before that stage's evidence supported it.",
    "debugging.stage_one_leaks_cause" => "its title, scenario, symptom, stage 1 question, teaching note or stage 1 hint named the cause or pointed " \
                                         "straight at it.",
    "debugging.underdetermined" => "it turned on a fact no stage stated, so more than one cause fit all of the evidence."
  }.freeze

  def self.line(cause) = LINES[cause]
end
