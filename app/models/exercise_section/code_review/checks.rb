# Extended into CodeReview, so each check answers as the kind's own class method (code_review.md).
module ExerciseSection::CodeReview::Checks
  Kind = ExerciseSection::CodeReview

  def refusal_failures = Kind::PrReview::FAILURES

  def refusal_codes = %w[snippet_missing snippet_too_long file_count_wrong file_incomplete file_too_long path_invalid
                         changed_lines_unresolved pr_review_artifact_invalid pr_review_changed_lines_unresolved pr_review_key_invalid pr_review_steps_mismatch parts_unusable parts_unexpected] + Kind::BugHunt::REFUSAL_CODES

  def reject_unusable!(section, language: nil, file_range: 1..1, mode: nil, variant_target: nil, support_mode: nil, **)
    reject_unusable_steps!(section, support_mode)
    return reject_bug_hunt!(section) if Kind::BugHunt.mode?(mode)

    pr_review = ingest_variant?(mode: mode)
    reject_unusable_pr_context!(section, support_mode) if pr_review
    section.delete(Kind::BugHunt::PURPOSE_FIELD)
    unless multi_file_range?(file_range)
      reject_unusable_snippet!(section)
      return drop_file_fields!(section)
    end

    raise ArgumentError, "missing keyword: :language" if language.nil?

    Kind::FILE_SLOTS.each { |number| reject_incomplete_file!(section, number) }
    shown = files(section)
    reject_wrong_file_count!(section, shown.size, file_range)
    reject_long_files!(shown)
    reject_invalid_paths!(shown)
    if pr_review && !Kind::PrReview.valid_files?(shown)
      refuse!("pr_review_artifact_invalid", "PR Review requires valid Ruby code in relative application paths", failure: "files_invalid")
    end
    resolve_changed_lines!(section, language, strict: pr_review)
    reject_unusable_pr_key!(section, variant_target, support_mode) if pr_review
    drop_absent_files!(section)
  end

  def file_line_counts(files) = files.map { |file| shown_lines(file.code) }

  private

  def reject_unusable_pr_context!(section, support_mode)
    failure = Kind::PrReview.context_failure(section, file_parts: Kind::FILE_PARTS, guided: guided_mode?(support_mode))
    refuse!("pr_review_artifact_invalid", "PR Review returned invalid public context or unsupported fields", failure: failure) if failure
  end

  def reject_unusable_pr_key!(section, target, support_mode)
    failure = Kind::PrReview.key_failure(section, target: target)
    refuse!("pr_review_key_invalid", "PR Review requires a grounded key matching the requested case", failure: failure) if failure
    mismatch = Kind::PrReview::Guided.steps_mismatch(section, target: target) if guided_mode?(support_mode)
    refuse!("pr_review_steps_mismatch", "Guided PR Review #{mismatch}") if mismatch
  end

  def reject_unusable_snippet!(section)
    snippet = section["snippet"]
    refuse!("snippet_missing", "Code review returned no usable snippet") unless usable_text?(snippet)

    lines = shown_lines(snippet)
    return if lines <= Kind::MAX_SNIPPET_LINES

    refuse!("snippet_too_long", "Code review snippet runs #{lines} lines, past #{Kind::MAX_SNIPPET_LINES}")
  end

  def reject_incomplete_file!(section, number)
    path, code, changed = file_parts(section, number)
    given = [ path, code ].reject(&:nil?)
    complete = given.empty? || (given.size == 2 && given.all? { |text| usable_text?(text) })
    return if complete && (changed.nil? || list_of?(changed, String))

    refuse!("file_incomplete", "Code review file #{number} is incomplete or has a field of the wrong type")
  end

  def reject_wrong_file_count!(section, count, file_range)
    return if section["snippet"].nil? && file_range.cover?(count)

    refuse!("file_count_wrong", "Code review has #{count} complete files and #{section["snippet"].nil? ? 'no' : 'a'} snippet, " \
                                "where #{file_range.min} to #{file_range.max} files were asked for")
  end

  def reject_long_files!(shown)
    counts = file_line_counts(shown)
    longest = counts.max.to_i
    refuse!("file_too_long", "A code review file runs #{longest} lines, past #{Kind::MAX_FILE_LINES}") if longest > Kind::MAX_FILE_LINES
    return if counts.sum <= Kind::MAX_SNIPPET_LINES

    refuse!("file_too_long", "Code review files run #{counts.sum} lines together, past #{Kind::MAX_SNIPPET_LINES}")
  end

  def reject_invalid_paths!(shown)
    longest = shown.map { |file| file.path.length }.max.to_i
    refuse!("path_invalid", "A code review path runs #{longest} characters, past #{Kind::MAX_PATH_LENGTH}") if longest > Kind::MAX_PATH_LENGTH
    refuse!("path_invalid", "A code review path holds a control character") if shown.any? { |file| file.path.match?(/[[:cntrl:]]/) }
    return if shown.map(&:path).uniq.size == shown.size

    refuse!("path_invalid", "Two code review files share a path")
  end

  def resolve_changed_lines!(section, language, strict: false)
    resolved = Kind::FILE_SLOTS.to_h do |number|
      _, code, changed = file_parts(section, number)
      lines = usable_text?(code) ? Array(changed).filter_map { |quote| KeyQuote.line(code, quote, language: language) } : []
      if strict && lines.size != Array(changed).size
        refuse!("pr_review_changed_lines_unresolved", "A PR Review changed-line quote did not resolve uniquely")
      end
      [ number, lines.flat_map(&:to_a).uniq.sort ]
    end
    refuse!("changed_lines_unresolved", "No code review file has a changed line its quotes resolve to") if resolved.values.all?(&:empty?)

    resolved.each { |number, lines| section["file_#{number}_changed_lines"] = lines if usable_text?(section["file_#{number}_code"]) }
  end

  def drop_absent_files!(section)
    Kind::FILE_SLOTS.each do |number|
      path, code, = file_parts(section, number)
      Kind::FILE_FIELDS.each { |part| section.delete("file_#{number}_#{part}") } if path.nil? && code.nil?
    end
  end

  def drop_file_fields!(section)
    Kind::FILE_SLOTS.each { |number| Kind::FILE_FIELDS.each { |part| section.delete("file_#{number}_#{part}") } }
  end

  def list_of?(value, type) = value.is_a?(Array) && value.all?(type)
end
