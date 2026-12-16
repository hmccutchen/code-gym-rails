# Design notes: docs/code-notes/app/models/exercise_section/code_review.md
class ExerciseSection::CodeReview < ExerciseSection
  extend PlantedKey::Kind
  extend Guided
  extend BugHunt::Checks
  extend BugHunt::KindHooks
  extend Checks

  KEY_FIELDS = %w[issue why_it_matters fix].freeze

  MAX_SNIPPET_LINES = RealSource::MAX_LINES

  MAX_FILE_LINES = 15

  MAX_PATH_LENGTH = 120

  FILE_SLOTS = 1..3

  CHANGED_PART = "changed"

  FILE_PARTS = [ "path", "code", CHANGED_PART ].freeze

  FILE_FIELDS = (FILE_PARTS + %w[changed_lines]).freeze

  FILE_CODE_FIELDS = FILE_SLOTS.map { |number| "file_#{number}_code" }.freeze

  MULTI_FILE_RANGES = { "junior" => 1..1, "mid_level" => 2..2, "senior" => 2..3, "principal_engineer" => 2..3 }.freeze

  RUNG_GUIDANCE = {
    "junior" => "Diagnose a visible local issue, its consequence and a working fix in the shown artifact.",
    "mid_level" => "Diagnose the issue by following calls or data: trace the code to explain the consequence and fix.",
    "senior" => "Diagnose why the issue matters under a stated constraint; the fix must respect that constraint.",
    "principal_engineer" => "Weigh the fix's system-wide costs against the issue, using stated facts rather than extra files or defects."
  }.freeze

  HIDDEN_KEY_LINE = PlantedKey.hidden_key_line(fields: %w[question scenario teaching_note diagram], before: "reads the snippet",
                                                quoted: "the code").freeze

  KEY_FIELD_SCHEMA = [
    %("issue":          "string — a few sentences: what is wrong and where, quoting the code in backticks"),
    %("why_it_matters": "string — a few sentences: what goes wrong because of it in this code"),
    %("fix":            "string — a few sentences: a fix that works as written")
  ].freeze

  def self.family = ExerciseSection::Families::CODE_REVIEW

  def self.answer_key_schema(*fields) = %("answer_key": {\n#{(KEY_FIELD_SCHEMA + fields).map { |line| "      #{line}" }.join(",\n")}\n    })

  ANSWER_KEY_SCHEMA = answer_key_schema.freeze

  def self.file_range(files:, rung:, mode:)
    return PrReview::FILE_RANGE if ingest_variant?(mode: mode)

    files == :multi ? MULTI_FILE_RANGES.fetch(rung, MULTI_FILE_RANGES.fetch("junior")) : 1..1
  end

  def self.multi_file_range?(file_range) = file_range.max > 1

  def self.finding_host?(plan, files:)
    plan.code_review_mode == :application_code && plan.code_review_source.nil? && files == (1..1)
  end

  def self.finding_host_fields = APPLICATION_CODE.plan_fields(roll_mode: nil, source_for: ->(_mode) { })

  def self.finding_artifact?(section)
    !bug_hunt?(section) && files(section).empty? && !section.key?(PrReview::FIELD) &&
      section["snippet"].is_a?(String) && section["source"].blank?
  end

  def self.demand_mode(plan) = plan.code_review_mode

  def self.demand_quote_fields = %w[snippet scenario question]

  def self.demand_supported?(section, mode:)
    %w[application_code test_file schema_review].include?(mode.to_s) && section.is_a?(Hash) && !bug_hunt?(section) && files(section).empty? &&
      !section.key?(PrReview::FIELD) && section["snippet"].is_a?(String) && !ExerciseSection::SupportModes.guided?(section)
  end

  def self.key_context_fields = [ "snippet", "current_schema", *FILE_CODE_FIELDS ]

  def self.quoted_key_texts(key) = [ key&.dig("issue") ]

  def self.normalize_planted_key(section)
    return section[PlantedKey::FIELD] if PrReview.section?(section)

    key = PlantedKey.fields(section[PlantedKey::FIELD], KEY_FIELDS)
    return key.merge(BugHunt.optional_key_fields(section[PlantedKey::FIELD])) if key && bug_hunt?(section)
    return key unless key && files(section).any?

    key.merge(MultiFile.key_lists(section[PlantedKey::FIELD]))
  end

  def self.unusable_key_reason(section, key, language:)
    return if PrReview.section?(section)

    shown = files(section)
    MultiFile.unusable_key_reason(shown, key, language: language) if shown.any?
  end

  def self.quote_tally(section, language:)
    return super unless PrReview.section?(section)

    count = PlantedKey.read(section).fetch("evidence").size
    PlantedKey::QuoteTally.new(verbatim: count, reference: 0, scenario: 0, unresolved: [])
  end

  APPLICATION_CODE = ReviewType.new(key: "application_code", mode: :application_code, files: :single)
  TEST_FILE = ReviewType.new(key: "test_file", mode: :test_file, files: :single)
  SCHEMA_REVIEW = ReviewType.new(key: "schema_review", mode: :schema_review, files: :single)
  MULTI_FILE = ReviewType.new(key: "multi_file", files: :multi)

  def self.standing_variants = [ APPLICATION_CODE, TEST_FILE, SCHEMA_REVIEW, MULTI_FILE, PrReview ]

  def self.addition_variants = [ *standing_variants, BugHunt ]

  def self.select_delivery_variant(plan:, language:, rung:)
    return stepped_roll(plan) if guided_plan?(plan)

    target = PrReview.select_target(mode: plan.code_review_mode, language: language, rung: rung, source: plan.code_review_source)
    return plan unless target

    plan.with(**PrReview.plan_fields(target: target))
  end

  def self.presentation_key(section)
    :pr_review if PrReview.section?(section)
  end

  def self.grading_variant(section)
    PrReview::Grading if PrReview.section?(section)
  end

  def self.judge_variant(section)
    PrReview::Judgment if PrReview.section?(section)
  end

  def self.ingest_variant?(mode:) = mode == PrReview::MODE

  def self.ingest_variant_fields = PrReview::FIELDS

  def self.valid_ingest_variant_scope?(**options) = PrReview.valid_scope?(**options)

  def self.stamp_ingest_variant!(section) = section[PrReview::FIELD] = PrReview::VALUE

  def self.files(section)
    FILE_SLOTS.filter_map do |number|
      path, code, = file_parts(section, number)
      next unless usable_text?(path) && usable_text?(code)

      lines = section["file_#{number}_changed_lines"]
      File.new(path: path, code: code, changed: list_of?(lines, Integer) ? lines : [])
    end
  end

  NUMBERED_FILES_NOTE = "The page numbers each file's lines the way they are numbered here. " \
                        "The \"N | \" before each line is not part of the code, so never copy it into code you write."

  def self.requirements_context(section)
    return unless PrReview.section?(section)

    requirements = PrReview.public_requirements(section)
    return if requirements.empty?

    "Requirements:\n" + requirements.map.with_index(1) { |requirement, number| "#{number}. #{requirement}" }.join("\n")
  end

  def self.files_context(section) = numbered_files(section)&.then { |files| "#{NUMBERED_FILES_NOTE}\n#{files}" }

  def self.numbered_files(section) = files(section).map(&:prompt_text).join("\n").presence
  private_class_method :numbered_files

  def self.judge_hidden_fields = FILE_SLOTS.flat_map { |number| FILE_FIELDS.map { |field| "file_#{number}_#{field}" } }

  def self.judge_attachment(section)
    files = numbered_files(section)
    "The section's files, every line numbered, with \"Changed lines\" naming the lines the page marks as the change:\n#{files}" if files
  end

  def self.file_parts(section, number) = FILE_PARTS.map { |part| section["file_#{number}_#{part}"] }
  private_class_method :file_parts

  def self.arrange!(section, support_mode: nil, **)
    section.delete("diagram") if files(section).any? || bug_hunt?(section)
    arrange_guided_steps!(section) if guided_mode?(support_mode)
  end

  def self.diagrammable?
    true
  end

  def self.titled_label?
    false
  end

  def self.default_daily?
    true
  end

  def self.judge_task
    "Find the one planted issue in the snippet and say how to fix it."
  end

  def self.judge_task_for(section)
    return MultiFile::JUDGE_TASK if files(section).any?

    ExerciseSection::SupportModes.guided?(section) ? guided_judge_task : super
  end

  def self.judge_guidance_for(section)
    return MultiFile::JUDGE_GUIDANCE if files(section).any?

    ExerciseSection::SupportModes.guided?(section) ? guided_judge_guidance : super
  end

  def self.ships_unjudged?(section) = !PrReview.section?(section) && files(section).none? && !SupportModes.guided?(section) && super

  def self.discovery?
    true
  end

  def self.code_fields
    [ "snippet", *FILE_CODE_FIELDS ]
  end

  def self.prose_fields
    %w[scenario question teaching_note]
  end

  def self.difficulty_definition(rung:, mode: nil, section: nil)
    return super unless ingest_variant?(mode: mode)

    ExerciseSection::DifficultyDefinition.new(rung: rung, expectation: PrReview::RUNG_GUIDANCE.fetch(rung))
  end

  # A RealSource excerpt's own instruction replaces the mode's toy line.
  def self.generation_guidance(vocabulary:, label:, mode: nil, artifact: nil, test_framework: nil, source: nil, rung: nil,
                               file_range: 1..1, code_style: nil, gotcha: nil, pr_review_target: nil, support_mode: nil, **)
    return PrReview::Generation.guidance(vocabulary: vocabulary, target: pr_review_target) if ingest_variant?(mode: mode)
    return BugHunt::Prompt.guidance(gotcha: gotcha, rung: rung, vocabulary: vocabulary) if BugHunt.mode?(mode)

    vocabulary_line = "- Choose the code_review concept from this vocabulary, exactly one: #{vocabulary.join(", ")}"
    if multi_file_range?(file_range)
      return MultiFile.guidance(file_range: file_range, label: label, mode: mode, artifact: artifact, test_framework: test_framework,
                                rung: rung, code_style: code_style, vocabulary: vocabulary,
                                shared_lines: [ vocabulary_line, MultiFile::HIDDEN_KEY_LINE ])
    end

    [ source ? source.instruction : content_instruction(label, mode, artifact, test_framework), vocabulary_line, HIDDEN_KEY_LINE,
      (guided_generation_guidance if guided_mode?(support_mode)) ].compact.join("\n")
  end

  def self.content_instruction(label, mode, artifact, test_framework)
    case mode
    when :test_file
      "- The code_review snippet must be #{test_framework} #{label} test file — a realistic test file exhibiting one real test smell, same question shape (\"what's the issue here, and how would you fix it\")."
    when :schema_review
      "- The code_review snippet must be #{artifact}, ~10-15 lines, containing one planted data-modeling flaw. Same question shape as any other code_review (\"what's the issue here, and how would you fix it\") — the engineer reviews the proposed change, not prose about it."
    else
      "- The code_review snippet must be realistic #{label} code — not toy examples."
    end
  end
  private_class_method :content_instruction

  # Keep the snippet's language out of here: the instruction line above is its one authoritative statement.
  def self.schema_fragment(label:, file_range: 1..1, mode: nil, support_mode: nil, **)
    return PrReview::Generation.schema_fragment if ingest_variant?(mode: mode)
    return BugHunt::Prompt.schema_fragment if BugHunt.mode?(mode)
    return MultiFile.schema_fragment(file_range: file_range, answer_key: MultiFile::ANSWER_KEY_SCHEMA) if multi_file_range?(file_range)

    <<~SCHEMA.chomp
      "code_review": {
          "question": "string — what to find/fix",
          "snippet":  "string — ~10-15 lines, matching the code_review snippet instruction above",
          "teaching_note": "string — 1-2 sentence hint toward the key insight, never the answer",
          "concept": "string — exactly one concept from the provided vocabulary",
          "scenario": "string — the concrete business-domain framing, e.g. 'inventory restocking service'",
          "diagram":  "string — Mermaid source showing the structure this snippet describes, or an empty string if no diagram would help",#{guided_schema_fields if guided_mode?(support_mode)}
          #{ANSWER_KEY_SCHEMA}
        }
    SCHEMA
  end

  IMPROVED_CODE_FILES_LINE = "This section shows several files, so start each changed file's part with a line " \
                             "\"File: <path>\", the path exactly as shown above, and leave out a file the fix doesn't change."

  def self.grading_note(section:, answer:)
    return BugHunt::Prompt::GRADING_NOTE if bug_hunt?(section)
    return MultiFile::GRADING_NOTE if files(section).any?

    "Main point: the one planted issue — the defect in the snippet, the smell in the test file, or the flaw in the migration.\n" \
    "Essential pieces: why it is a problem in this code, and a fix that would work as written.#{guided_grading_line(section)}"
  end

  def self.improved_code_instruction(section:, answered:)
    [ super, (IMPROVED_CODE_FILES_LINE if files(section).any?) ].compact.join(". ")
  end

  def self.review_context(section:, answer:, rating:)
    [
      "Code Review question: #{section["question"]}",
      snippet_context(section) || files_context(section) || "Code snippet: #{section["snippet"]}",
      ("No program output was shown to the engineer." if bug_hunt?(section)),
      current_schema_lines(section["current_schema"]),
      review_answer_lines(section, answer, rating)
    ].compact.join("\n")
  end

  def self.current_schema_lines(schema)
    return if schema.blank?

    <<~SCHEMA.chomp
      Current schema — the real table(s) as they stand today in db/schema.rb. The snippet is a new migration proposed against them, so a column or index already here is not part of the flaw and the answer does not need to add it:
      #{schema}
    SCHEMA
  end
  private_class_method :current_schema_lines
end
