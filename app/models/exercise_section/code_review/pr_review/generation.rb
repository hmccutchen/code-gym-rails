# Design notes: docs/code-notes/app/models/exercise_section/code_review/pr_review/generation.md
module ExerciseSection::CodeReview::PrReview::Generation
  PrReview = ExerciseSection::CodeReview::PrReview

  CASE_GUIDANCE = {
    "acceptable" => "The change must meet every stated requirement and have no material blocker. Do not manufacture criticism to fill the key.",
    "flawed" => "Give the change exactly one meaningful blocker a reviewer could verify from the shown files and requirements."
  }.freeze

  def self.guidance(vocabulary:, target:)
    <<~PROMPT.chomp
      - Private PR Review target: #{target}. #{CASE_GUIDANCE.fetch(target)}
      - For this Code Review section, the private target governs whether the change has a defect. Other Code Review guidance about finding a defect applies only to a flawed target.
      - Show exactly two related Ruby application excerpts after one bounded change to a service and caller or a model and service. Include the context needed to assess the requirements. An unchanged file may have an empty changed-line list. At least one file must mark a change.
      - Choose the code_review concept from this vocabulary, exactly one: #{vocabulary.join(", ")}
      - Keep the public question neutral for either target. Ask what changed, what the code does across the two files, and what effect it has against the requirements. Ask the reviewer to support approval, an evidence-based nonblocking concern, or a blocker. A concise supported approval can fully answer the prompt.
      - State the intent in one short scenario and give #{count(PrReview::REQUIREMENT_COUNT)} checkable requirements. Give each requirement one concrete condition and outcome. The question, scenario, requirements, and code comments must not label the case, hint at a defect, or disclose a verdict. Leave out "teaching_note" and "diagram" even where other guidance asks for them, and add no hint, public finding, or variant marker.
      - Use answer_key for the private target, reason, evidence, and behavior record. For a flawed case, state the blocker and its worked outcome. For an acceptable case, explain why approval is supported. Anchor the reason in exact shown lines.
      - In the private behavior record, #{PrReview::BEHAVIOR_GUIDANCE}
      - Write the question, the scenario, each requirement, the reason and each behavior result on one line, with no line break, within the character limits the schema states.
      - The answer_key holds exactly #{quoted(PrReview::KEY_FIELDS)}, and its behavior holds exactly #{quoted(PrReview::BEHAVIOR_FIELDS)}. The behavior's "requirement" is a whole number from 1 to the number of requirements, never a string. Its "expected" and "observed" are JSON strings, even when they hold a number or a Ruby literal.
      - Give #{count(PrReview::EVIDENCE_COUNT)} evidence entries, each holding exactly #{quoted(PrReview::EVIDENCE_FIELDS)}, no two quoting the same line. The path is one of the file paths exactly as given. The quote is one whole line copied from that file's code, without backticks and never part of a line, and a line that appears only once in that file.
      - Each changed-line entry is one whole line copied from its file's code, a line that appears only once in that file.
      - Return only the code_review fields the schema shows, and no other field.
    PROMPT
  end

  def self.schema_fragment(guided_fields: nil)
    <<~SCHEMA.chomp
      "code_review": {
          "question": "string — the same neutral question for either private target, #{prose_limit(PrReview::MAX_QUESTION_LENGTH)}",
          "concept": "string — exactly one concept from the provided vocabulary",
          "scenario": "string — the concrete business-domain framing and intent of the change, #{prose_limit(PrReview::MAX_SCENARIO_LENGTH)}",
          "requirements": ["string — #{count(PrReview::REQUIREMENT_COUNT)} short and checkable requirements in total, each #{prose_limit(PrReview::MAX_REQUIREMENT_LENGTH)}"],
          #{(1..PrReview::FILE_RANGE.end).map { |number| file_fields(number) }.join(",\n    ")},#{guided_fields}
          "answer_key": {
              "case": "string — the private target, #{PrReview::CASES.join(" or ")}",
              "reason": "string — evidence for approval or a meaningful blocker and its outcome, #{prose_limit(PrReview::MAX_REASON_LENGTH)}",
              "behavior": { "requirement": 1, "expected": "string — required result, #{outcome_limit}", "observed": "string — actual result, #{outcome_limit}" },
              "evidence": [{ "path": "string — one shown file path, exactly as given", "quote": "string — one whole code line from that file, at most #{PrReview::MAX_QUOTE_LENGTH} characters" }]
          }
        }
    SCHEMA
  end

  def self.file_fields(number)
    [
      %("file_#{number}_path": "string — the path for file #{number}, #{PrReview::PATH_RULE}, ) +
        %(at most #{ExerciseSection::CodeReview::MAX_PATH_LENGTH} characters"),
      %("file_#{number}_code": "string — the parseable Ruby excerpt after the change, at most #{ExerciseSection::CodeReview::MAX_FILE_LINES} lines"),
      %("file_#{number}_changed": ["string — each changed line in file #{number}, copied exactly"])
    ].join(",\n    ")
  end
  def self.count(range) = "#{range.min} to #{range.max}"

  def self.quoted(fields) = fields.map { |field| %("#{field}") }.to_sentence(last_word_connector: " and ")

  def self.outcome_limit = prose_limit(PrReview::MAX_OUTCOME_LENGTH)

  def self.prose_limit(limit) = "at most #{PrReview.prose_target(limit)} characters"

  private_class_method :file_fields, :count, :quoted, :outcome_limit, :prose_limit
end
