class RecallQuestionIngest
  REPLY_FIELDS = %w[stem correct_answer distractors explanation].freeze
  DISTRACTORS = (2..(RecallGeneratedQuestion::CHOICE_IDS.size - 1))

  def self.call(reply, objective:, question_id:, random: Random)
    return unless reply.is_a?(Hash) && reply.keys.sort == REPLY_FIELDS.sort && usable_texts?(reply)

    correct = reply["correct_answer"].strip
    return if comparable(reply["stem"]).include?(comparable(correct))

    texts = ([ correct ] + reply["distractors"].map(&:strip)).shuffle(random: random)
    choices = texts.zip(RecallGeneratedQuestion::CHOICE_IDS).map { |text, id| { "id" => id, "text" => text } }
    payload = { "schema_version" => RecallGeneratedQuestion::SCHEMA_VERSION, "concept" => objective.concept, "bucket" => objective.bucket,
      "purpose" => objective.purpose, "stem" => reply["stem"].strip, "choices" => choices,
      "correct_choice_id" => choices[texts.index(correct)]["id"], "explanation" => reply["explanation"].strip }
    payload if RecallGeneratedQuestion.load(id: question_id, version: RecallGeneratedQuestion::VERSION, payload: payload)
  end

  def self.usable_texts?(reply)
    distractors = reply["distractors"]
    [ reply["stem"], reply["correct_answer"], reply["explanation"] ].all?(String) &&
      distractors.is_a?(Array) && DISTRACTORS.cover?(distractors.size) && distractors.all?(String)
  end

  def self.comparable(text) = text.squish.downcase

  private_class_method :usable_texts?, :comparable
end
