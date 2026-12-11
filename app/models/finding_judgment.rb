require "prism"

class FindingJudgment
  attr_reader :source, :criterion, :prior_artifact

  def self.for(user, source)
    current(user, source) || raise(ArgumentError, "Finding evidence is no longer eligible")
  end

  def self.current(user, source, language: nil)
    response = user.daily_responses.find_by(id: source.response_id)
    return unless response && (!language || response.daily_exercise.language == language)

    current = FindingSource.for(response, source.section_key)
    return unless current && current.user_id == user.id && current.finding_key == source.finding_key

    new(current, prior_section: response.section_data(current.section_key))
  end

  def initialize(source, prior_section:)
    @source = source
    @criterion = FindingCriterion.find(source.criterion, version: source.criterion_version)
    raise ArgumentError, "Unsupported finding criterion" unless @criterion && @criterion.kind == source.section_key && @criterion.concept == source.concept
    raise ArgumentError, "Invalid finding source anchor" unless self.class.anchored?(prior_section, @criterion, source.artifact_quote)

    @prior_artifact = FindingCriterion.artifact_text(prior_section, @criterion).dup.freeze
  end

  def validate_plan!(plan, language:, files:)
    kind = ExerciseSection.for(criterion.kind)
    hosts = DayHosts.new(language, mode: plan.code_review_mode, gotcha: plan.code_review_gotcha, featured_concept: plan.featured_concept)
    assignment = plan.assignments[kind.key]
    return if plan.kinds == [ kind ] && hosts.can_tag?(kind, criterion.concept, source.bucket) &&
      (!assignment || assignment[:concept] == criterion.concept) && kind.finding_host?(plan, files: files)

    raise ArgumentError, "The plan cannot host this finding"
  end

  def matches?(section, verdict)
    verdict.status == :keep && verdict.finding_criterion == criterion.id && section["concept"] == criterion.concept &&
      self.class.anchored?(section, criterion, verdict.finding_quote) && fresh?(section, verdict.finding_quote)
  end

  def sidecar(section, quote) = self.class.target_for(source, section, quote)

  def self.target_for(source, section, quote)
    { "user_id" => source.user_id, "source_response_id" => source.response_id, "source_section_key" => source.section_key,
      "finding_key" => source.finding_key, "criterion" => source.criterion, "criterion_version" => source.criterion_version,
      "section_key" => source.section_key, "artifact_quote" => quote, "artifact_digest" => digest(section) }
  end

  def self.anchored?(section, criterion, quote) = FindingCriterion.anchored?(section, criterion, quote)

  def self.parse(raw, section)
    raise JudgeVerdict::Invalid, "Invalid finding judgment" unless raw.is_a?(Hash)
    return JudgeVerdict.new(status: :reject, principle: "scope_mismatch") if raw == { "status" => "reject" }

    entry = FindingCriterion.find(raw["criterion"], version: FindingCriterion::VERSION)
    unless raw.keys.sort == %w[artifact_quote criterion status] && raw["status"] == "keep" && anchored?(section, entry, raw["artifact_quote"])
      raise JudgeVerdict::Invalid, "Invalid finding judgment"
    end

    JudgeVerdict.new(status: :keep, finding_criterion: entry.id, finding_quote: raw.fetch("artifact_quote"))
  end

  def self.digest(section) = FindingCriterion.digest(section)

  private

  def fresh?(section, quote)
    artifact = FindingCriterion.artifact_text(section, criterion)
    return artifact.squish != prior_artifact.squish unless criterion.artifact_field == "snippet"

    associations = grounded_associations(source.artifact_quote, quote)
    ruby_shape(artifact, associations) != ruby_shape(prior_artifact, associations)
  end

  def ruby_shape(text, associations)
    parsed = Prism.parse_lex(text)
    return text.squish unless parsed.success?

    tree, lexed = parsed.value
    tokens = lexed.map(&:first).reject { |token| %i[IGNORED_NEWLINE COMMENT].include?(token.type) }
    locals = tree.breadth_first_search_all { |node| node.respond_to?(:locals) }.flat_map(&:locals).map(&:to_s)
    readers = tree.breadth_first_search_all { |node| node.is_a?(Prism::CallNode) && associations.include?(node.location.slice) }
    reader_offsets = readers.map { |node| node.message_loc.start_offset }
    aliases = {}
    tokens.each_with_index.map do |token, index|
      previous = tokens[index - 1] if index.positive?
      if reader_offsets.include?(token.location.start_offset)
        [ :association ]
      elsif variable_token?(token, previous, tokens[index + 1], locals)
        [ token.type, aliases.fetch(token.value) { aliases[token.value] = aliases.size } ]
      else
        [ token.type, token.value ]
      end
    end
  end

  def variable_token?(token, previous, following, locals)
    return false unless %i[IDENTIFIER CONSTANT].include?(token.type) && token.value.match?(/\A[[:alpha:]_]\w*\z/)
    return false if %i[DOT AMPERSAND_DOT COLON_COLON KEYWORD_DEF SYMBOL_BEGIN].include?(previous&.type)
    return false if following&.type == :PARENTHESIS_LEFT

    locals.include?(token.value) || %i[DOT AMPERSAND_DOT].include?(following&.type)
  end

  def grounded_associations(original, observed)
    return [] unless criterion.id == "per_parent_association_query"

    quotes = [ original, observed ]
    quotes.all? { |quote| quote.match?(/\A[a-z_]\w*\.[a-z_]\w*\z/) } ? quotes : []
  end
end
