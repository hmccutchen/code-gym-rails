# Design notes: docs/code-notes/app/models/exercise_section/parsons_problem.md
class ExerciseSection::ParsonsProblem < ExerciseSection
  ANSWER_PREFIX = "order:".freeze

  TOKEN_LENGTH = 16

  BLOCK_COUNT = (5..8).freeze

  RUNG_GUIDANCE = {
    "junior" => "Order the supplied coherent blocks by direct data dependencies; no written explanation is required.",
    "mid_level" => "Order the supplied blocks by following control flow: trace state rather than matching labels.",
    "senior" => "Order the supplied blocks by resolving interacting dependencies or a stated failure path.",
    "principal_engineer" => "Order the supplied blocks under a stated system-wide constraint, such as retry safety; no extra blocks or written answer."
  }.freeze

  NO_BLOCKS_WALKTHROUGH =
    "This section's blocks are missing from the stored exercise, so say only that the exercise data is unavailable.".freeze

  def self.family = ExerciseSection::Families::IMPLEMENTATION

  class << self
    def practice_guidance(mode:)
      "#{super} Keep the block-order task and deterministic order grading; do not reveal the correct order or add a written explanation."
    end

    def improved_code?
      false
    end

    def refusal_codes = %w[blocks_missing blocks_count]

    def reject_unusable!(section, **)
      blocks = section["blocks"]
      refuse!("blocks_missing", "Parsons problem returned no usable blocks list") unless usable_blocks?(blocks)
      return if BLOCK_COUNT.cover?(blocks.size)

      refuse!("blocks_count", "Parsons problem returned #{blocks.size} blocks, not #{BLOCK_COUNT.min} to #{BLOCK_COUNT.max}")
    end

    private def usable_blocks?(blocks)
      blocks.is_a?(Array) && blocks.any? && blocks.all? { |block| usable_text?(block) }
    end

    def arrange!(section, **)
      return unless section["blocks"].is_a?(Array)

      identity = (0...section["blocks"].size).to_a
      order    = identity.shuffle
      order    = identity.shuffle while order == identity && identity.size > 1
      section["display_order"] = order
    end

    def fixed_rating(section:, answer:)
      blocks = Array(section["blocks"])

      grade(submitted_order(answer, blocks.size), blocks.size)[:rating]
    end

    def rating_fixed?
      true
    end

    def block_token(block_id, exercise:, key:, section_data:)
      OpenSSL::HMAC.hexdigest(
        "SHA256", Rails.application.secret_key_base,
        "parsons:#{exercise&.id}:#{key}:#{problem_digest(section_data)}:#{block_id}"
      ).first(TOKEN_LENGTH)
    end

    # JSON, not a join: provider blocks can contain any separator, so a join lets two puzzles share a digest.
    def problem_digest(section_data)
      OpenSSL::Digest::SHA256.hexdigest(
        Array(section_data&.dig("blocks")).map(&:to_s).to_json
      ).first(TOKEN_LENGTH)
    end

    # Refuses an order these tokens can't account for; accepting "order:0,1,2" would hand over the answer the tokens hide.
    def decode_answer(value, exercise: nil, key: nil, section_data: nil)
      count = Array(section_data&.dig("blocks")).size
      text  = value.to_s
      return value if count.zero? || !text.start_with?(ANSWER_PREFIX)

      tokens = token_ids(exercise: exercise, key: key, section_data: section_data)
      ids    = text.delete_prefix(ANSWER_PREFIX).split(",").map { |t| tokens[t.strip] }
      return if ids.any?(&:nil?)

      ANSWER_PREFIX + ids.join(",")
    end

    def token_answer(answer:, exercise:, key:, section_data:)
      ids = submitted_order(answer, Array(section_data&.dig("blocks")).size)
      return "" if ids.empty?

      ANSWER_PREFIX + ids.map { |id| block_token(id, exercise: exercise, key: key, section_data: section_data) }.join(",")
    end

    def token_ids(exercise:, key:, section_data:)
      count = Array(section_data&.dig("blocks")).size
      (0...count).to_h { |id| [ block_token(id, exercise: exercise, key: key, section_data: section_data), id ] }
    end

    def judge_task
      "Arrange the blocks into the working order."
    end

    def discovery?
      true
    end

    def excluded_vocabulary_keys
      [ :data_modeling, :domain_modeling, :meta_skill, :code_smell, :oo_design, :module_design,
        :silent_correctness ]
    end

    def answer_partial
      "responses/answers/parsons_problem"
    end

    def answered?(value, section_data = nil)
      blocks = Array(section_data&.dig("blocks"))
      submitted_order(value, blocks.size).any?
    end

    def answer_for(value, _section_data = nil)
      value.presence
    end

    def generation_guidance(vocabulary:, label:, **)
      <<~GUIDANCE.chomp
        - The "#{key}" section is a PARSONS PROBLEM: return "blocks" as #{BLOCK_COUNT.min} to #{BLOCK_COUNT.max} short code blocks IN THE CORRECT FINAL ORDER — the app shuffles them for display, you must never shuffle them yourself. Each block should be one coherent unit (a full line, or a short logically-grouped set of lines) — never a single token or a bare punctuation mark, since reordering individual tokens is busywork rather than the exercise.
        - Choose the parsons_problem concept from this vocabulary, exactly one: #{vocabulary.join(", ")}
      GUIDANCE
    end

    def schema_fragment(label:, **)
      <<~SCHEMA.chomp
        "parsons_problem": {
            "title":    "string",
            "scenario": "string — the concrete business-domain framing, e.g. 'inventory restocking service'",
            "question": "string — e.g. 'Arrange these blocks into the correct working solution'",
            "blocks":   ["string — one logical line or short cohesive group of lines, IN THE CORRECT FINAL ORDER", "string — the next block in correct order", "... (#{BLOCK_COUNT.min}-#{BLOCK_COUNT.max} blocks total)"],
            "teaching_note": "string — 1-2 sentence hint toward the key insight, never the answer",
            "concept": "string — exactly one concept from the provided vocabulary"
          }
      SCHEMA
    end

    def parse_order(answer)
      text = answer.to_s
      return [] unless text.start_with?(ANSWER_PREFIX)

      text.delete_prefix(ANSWER_PREFIX).split(",").filter_map { |s| Integer(s, exception: false) }
    end

    def normalize_order(ids, block_count)
      return [] unless ids.size == block_count && ids.uniq.size == block_count
      return [] unless ids.all? { |id| valid_id?(id, block_count) }

      ids
    end

    def valid_id?(id, block_count)
      id.is_a?(Integer) && id >= 0 && id < block_count
    end

    # Use this, not parse_order: "order:0,1,2,3,4,999" parses to a list whose prefix is the perfect identity order.
    def submitted_order(answer, block_count)
      normalize_order(parse_order(answer), block_count)
    end

    def initial_order(answer:, display_order:, block_count:)
      [ parse_order(answer), Array(display_order) ]
        .filter_map { |ids| normalize_order(ids, block_count).presence }
        .first || (0...block_count).to_a
    end

    # Normalizes first so a valid prefix plus garbage can't grade as exact; no `when 1`, since one lone misplaced block is impossible.
    def grade(submitted_ids, block_count)
      submitted_ids = normalize_order(submitted_ids, block_count)
      padded        = Array.new(block_count) { |i| submitted_ids[i] }
      mismatches    = padded.each_index.count { |i| padded[i] != i }

      rating =
        case mismatches
        when 0 then "strong"
        when 2 then "solid"
        else mismatches <= (block_count / 2.0).ceil ? "developing" : "beginner"
        end

      { mismatches: mismatches, rating: rating }
    end

    def review_context(section:, answer:, rating:)
      <<~CONTEXT.chomp
        Parsons Problem (#{section["title"]}): #{section["question"]}
        Their self-rating: #{rating.presence || '(none given)'}
      CONTEXT
    end

    def grading_note(section:, answer:)
      blocks    = Array(section["blocks"])
      submitted = submitted_order(answer, blocks.size)

      <<~PARSONS.chomp
        #{correct_block_order(blocks)}
        What they misplaced: #{describe_mismatches(blocks, submitted)}
        Verified result (already scored in Ruby — do not re-judge correctness or propose a different rating): #{grade(submitted, blocks.size)[:mismatches]} block(s) out of place.

        Explain WHY the misplaced blocks belong where they do — cite the actual dependency or logical reason (e.g. "this block uses a variable an earlier block declares, so it must come after it"), grounded strictly in the verified result above. Do not output a "rating" judgement of your own for this section; the rating is fixed by the verified result, not by you.
      PARSONS
    end

    def walkthrough_note(section:)
      blocks = Array(section["blocks"])
      return NO_BLOCKS_WALKTHROUGH if blocks.empty?

      <<~PARSONS.chomp
        #{correct_block_order(blocks)}

        Explain WHY each block belongs where it does — cite the actual dependency or logical reason (e.g. "this block uses a variable an earlier block declares, so it must come after it").
      PARSONS
    end

    def correct_block_order(blocks)
      "Correct blocks, in order: #{blocks.each_with_index.map { |b, i| "#{i + 1}. #{b}" }.join(" / ")}"
    end

    def describe_mismatches(blocks, submitted_ids)
      submitted_ids = normalize_order(submitted_ids, blocks.size)
      padded = Array.new(blocks.size) { |i| submitted_ids[i] }
      descriptions = padded.each_index.filter_map { |i|
        next if padded[i] == i
        got = valid_id?(padded[i], blocks.size) ? "\"#{blocks[padded[i]]}\"" : "(nothing submitted)"
        "position #{i + 1} has #{got} (correct block there: \"#{blocks[i]}\")"
      }
      descriptions.any? ? descriptions.join("; ") : "exact match — no blocks misplaced"
    end
  end
end
