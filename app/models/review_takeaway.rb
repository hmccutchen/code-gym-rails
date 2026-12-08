class ReviewTakeaway
  MAX_LENGTH = 400
  PARAGRAPH_BREAK = /[\r\n\u0085\u2028\u2029]/
  CONTEXT_POINTER = /\b(?:above|below|as noted|as discussed|the former|the latter)\b/i
  NON_DECLARATIVE = /[?!]|<(?:\/?[a-z]|[!?])[^>]*>/i
  PROSE_WORD = /[[:alpha:]]+(?:['’-][[:alpha:]]+)*/

  def self.call(response, section)
    entry = EssentialReviewEntry.call(response, section)
    entry.text if entry && compact_prose?(entry.text)
  end

  def self.compact_prose?(entry)
    return false if entry.length > MAX_LENGTH || entry.match?(PARAGRAPH_BREAK) || !entry.end_with?(".")

    prose = mask_inline_code(entry)
    return false if prose.nil? || prose.match?(NON_DECLARATIVE) || prose.match?(CONTEXT_POINTER)

    sentences = prose.delete_suffix(".").split(/\. +/, -1)
    sentences.size.between?(1, 2) && sentences.all? { |sentence| sentence_candidate?(sentence) }
  end
  private_class_method :compact_prose?

  def self.mask_inline_code(text)
    segments = text.split("`", -1)
    return unless segments.size.odd?

    segments.each_with_index do |segment, index|
      next if index.even?
      return if segment.blank?

      segments[index] = "`"
    end
    segments.join
  end
  private_class_method :mask_inline_code

  def self.sentence_candidate?(sentence)
    sentence.match?(/\A[[:upper:]`]/) && !sentence.start_with?("This ", "That ", "It ") &&
      !sentence.include?(".") && sentence.scan(PROSE_WORD).size >= 3
  end
  private_class_method :sentence_candidate?
end
