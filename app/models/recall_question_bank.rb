class RecallQuestionBank
  FIELDS = %w[id version concept bucket stem choices correct_choice_id explanation sources safe_contexts conflict_concepts conflict_terms].freeze
  Question = Data.define(*FIELDS.map(&:to_sym)) do
    def public_payload = { id: id, version: version, stem: stem, choices: choices }
    def choice?(id) = choices.any? { |choice| choice.fetch("id") == id }
    def correct?(id) = correct_choice_id == id
  end

  def self.all = bank.all
  def self.find(id, version) = bank.find(id, version)
  def self.learn_text
    all.each_with_object({}) do |question, text|
      prefix = "recall.#{question.id}.#{question.version}"
      text["#{prefix}.stem"] = question.stem
      text["#{prefix}.explanation"] = question.explanation
      question.choices.each { |choice| text["#{prefix}.#{choice.fetch('id')}"] = choice.fetch("text") }
    end
  end

  def self.bank = @bank ||= new(YAML.safe_load_file(Rails.root.join("config/recall_questions.yml"), aliases: false))

  def initialize(entries)
    raise ArgumentError, "Recall bank must be a list" unless entries.is_a?(Array)

    @questions = entries.map { |entry| build(entry) }.freeze
    identities = @questions.map { |question| [ question.id, question.version ] }
    raise ArgumentError, "Duplicate recall version" unless identities.uniq == identities
  end

  def all = @questions.group_by(&:id).values.map { |versions| versions.max_by(&:version) }.freeze
  def find(id, version) = @questions.find { |question| question.id == id && question.version == version }

  private

  def build(entry)
    raise ArgumentError, "Unexpected recall fields" unless entry.is_a?(Hash) && entry.keys.sort == FIELDS.sort
    raise ArgumentError, "Invalid recall identity" unless token?(entry["id"]) && entry["version"].is_a?(Integer) && entry["version"].positive?
    raise ArgumentError, "Unknown recall concept" unless ConceptBucket.valid_identity?(concept: entry["concept"], bucket: entry["bucket"])
    raise ArgumentError, "Missing recall text" unless %w[stem explanation].all? { |field| text?(entry[field]) }
    raise ArgumentError, "Missing recall sources" unless text_list?(entry["sources"])
    raise ArgumentError, "Invalid recall choices" unless choices_valid?(entry)
    raise ArgumentError, "Invalid recall safety metadata" unless safety_valid?(entry)

    Question.new(**deep_freeze(entry.deep_dup).symbolize_keys)
  end

  def choices_valid?(entry)
    choices = entry["choices"]
    return false unless choices.is_a?(Array) && (3..4).cover?(choices.size)
    return false unless choices.all? { |choice| choice.is_a?(Hash) && choice.keys.sort == %w[id text] && token?(choice["id"]) && text?(choice["text"]) }

    ids = choices.pluck("id")
    ids.uniq == ids && choices.pluck("text").map { |text| text.strip.downcase }.uniq.size == choices.size && ids.include?(entry["correct_choice_id"])
  end

  def safety_valid?(entry)
    contexts = entry["safe_contexts"]
    return false unless contexts.is_a?(Array) && contexts.any? && contexts.all? { |context| context_valid?(context) }

    text_list?(entry["conflict_concepts"]) && entry["conflict_concepts"].include?(entry["concept"]) && text_list?(entry["conflict_terms"])
  end

  def context_valid?(context)
    return false unless context.is_a?(Hash) && context.keys.sort == %w[concept kind] && ExerciseSection.keys.include?(context["kind"])

    DailyExercise::LANGUAGES.any? do |language|
      ConceptBucket.valid_kind_identity?(kind: context["kind"], concept: context["concept"], bucket: ConceptBucket.for(context["kind"], language))
    end
  end

  def token?(value) = value.is_a?(String) && value.match?(/\A[a-z][a-z0-9_-]*\z/)
  def text?(value) = value.is_a?(String) && value.strip.present?
  def text_list?(value) = value.is_a?(Array) && value.any? && value.all? { |item| text?(item) } && value.uniq == value

  def deep_freeze(value)
    case value
    when Hash then value.each { |key, item| deep_freeze(key); deep_freeze(item) }
    when Array then value.each { |item| deep_freeze(item) }
    end
    value.freeze
  end
end
