# Design notes: docs/code-notes/app/prompts/generation_prompt.md
class GenerationPrompt
  include GenerationPrompt::ConceptGuidance

  def self.system_prompt(coach:, focus:)
    <<~PROMPT
      You are a senior #{coach} engineering coach generating personalized daily exercise sets.
      Your goal is to push engineers toward senior-level thinking: not just "what" but "why" and "when not to."
      Focus on #{focus}
      Return ONLY valid JSON — no markdown fences, no explanation outside the JSON.

      #{UserText::PROMPT_RULE}
    PROMPT
  end

  def initialize(user, language, plan:, history:, delivered_history:, difficulty:, ladders:, retention_annotation:,
                 kind_rungs: nil, skill_level: user.skill_level, adjustments: nil, focus_areas: user.focus_areas, reminders: nil)
    @focus_areas          = focus_areas
    @language             = language
    @plan                 = plan
    @history              = history
    @delivered_history    = delivered_history
    @difficulty           = difficulty
    @skill_level          = skill_level
    @kind_rungs           = kind_rungs || difficulty.rungs(skill_level: skill_level)
    @ladders              = ladders
    @retention_annotation = retention_annotation
    @adjustments          = adjustments
    @reminders            = reminders
  end

  def render(only: nil, fixed_concept: nil, retry_cause: nil)
    kinds = kinds_for(only)
    rungs = kinds.index_with { |kind| @kind_rungs.fetch(kind.key) }

    <<~PROMPT
      Generate a daily Code Gym exercise set for this engineer.

      Engineer profile:
      - Skill level: #{@skill_level} (#{User::SKILL_LEVELS.join(" → ")})
      #{focus_line(only || fixed_concept)}

      Reviewed answer evidence:
      #{history_text}

      Delivered content — repetition avoidance only:
      #{delivered_history_text}

      Concepts needing reinforcement right now: #{annotated_concepts(@plan.reinforcement)}
      #{fourth_reinforcement_line(kinds)}

      Instructions:
      - Use delivered notes only to avoid repetition. Delivered content and missing performance evidence imply nothing about difficulty, struggle, success or completion.
      #{rating_guidance(kinds)}
      - Prioritize focus areas they've missed or rated hard recently.
      #{topic_rotation_guidance}
      - Vary the concrete business-domain scenario and code structure across sessions, not just the concept — do not reuse the class/method names or narrative framing shown in the "framings:" notes above.
      #{ts_guidance}
      #{scenario_flavor_guidance(@plan.scenario_flavor)}
      - Each teaching_note must point toward how to think about the problem or the right question to ask — one or two sentences, never the full answer.
      - answer_scaffold (#{scaffolded_kinds_clause} only): #{ExerciseSection::MAX_SCAFFOLD_LABELS} labels at most, #{ExerciseSection::MAX_SCAFFOLD_LABEL_LENGTH} characters at most each, ending in a colon. These pre-fill the answer box, so write them for THIS question specifically — name the parts a complete answer to it must cover, in the order someone should think them through (e.g. for a caching decision: "Which option, and why:", "How you'd handle a stale entry:"). Generic prompts that would fit any question of this kind are a wasted scaffold. Each is a heading the engineer writes UNDER, so it must ask for something, never state or hint at the answer — the teaching_note rules apply here too.
      - Every "diagram" field is Mermaid source using ONLY `flowchart TD` or `graph LR`. Maximum 8 nodes. No styling directives, no subgraphs, no click handlers, no classDef — narrow syntax parses reliably, clever syntax does not. Node labels must be short (a few words); use quoted labels like A["Order service"] when a label contains spaces or punctuation.
      - A section's "diagram" depicts ONLY the structure its scenario or snippet already describes — the components, calls, state, and consumers as written, in the order they happen. Never diagram the fix, the corrected structure, or the answer, and never annotate a node as the problem, the bug, or the bottleneck. The engineer sees this BEFORE answering, so showing the shape of a problem must never reveal its solution.
      - When the snippet or scenario contains a loop, iteration, or repeated invocation that wraps the flow being diagrammed (e.g. a method called inside `each`/`for`/`while`), the diagram must make that repetition visible — either an explicit loop/iteration node in the call's path, or a labeled edge stating the per-item cardinality (e.g. "once per customer", "for each order"). A flat one-time call chain is not accurate for code that actually repeats. Do not manufacture a loop or cardinality label when the snippet has none.
      - Return an empty string for any "diagram" when a picture would not add anything beyond the text. An empty string is a perfectly good answer and is preferred over a forced or trivial diagram.
      #{sections_guidance(kinds, rungs)}
      #{data_modeling_idiom_guidance}
      #{meta_skill_framing_guidance}
      #{code_smell_naming_guidance}
      #{oo_design_violation_guidance}
      #{module_design_depth_guidance}
      #{silent_correctness_guidance}
      #{domain_modeling_guidance}
      #{reinforcement_guidance}#{fixed_concept_line(fixed_concept, retry_cause)}#{shared_concept_line(only)}
      #{retention_block(kinds, rungs)}
      #{established_block}
      #{fourth_retention_block(kinds)}
      #{fourth_established_block(kinds)}#{DifficultyGuidance.render(rungs: rungs, difficulty: @difficulty, ladders: @ladders, mode: @plan.code_review_mode, assigned: !@adjustments.nil?)}
      #{repeat_guidance}#{ReminderGuidance.render(@reminders)}

      Return JSON matching this schema exactly:
      #{schema_for(kinds)}
    PROMPT
  end

  def self.for_finding(prompt, criterion)
    <<~PROMPT
      #{prompt}
      Write a fresh, self-contained application taking about two to five minutes, with this concept: #{criterion.concept}.
      The task must require the engineer to demonstrate this reasoning: #{criterion.description}
      Ask for a concise explanation using concrete evidence. Change the situation, entities and code or plan.
      Preserve this kind's requirements. Keep the criterion, its identifier, and the solution out of learner-visible hints and framing.
    PROMPT
  end

  def schema(only: nil) = schema_for(kinds_for(only))

  private

  def rating_guidance(kinds)
    return PracticeGuidance.render(kinds: kinds, adjustments: @adjustments) if @adjustments

    <<~TEXT.chomp
      - If they've been rating exercises "too easy", increase difficulty and reduce explanation in the reference.
      - If they've been rating "too hard" or skipping sections, simplify and add more scaffolding.
    TEXT
  end

  def topic_rotation_guidance
    @adjustments ? "- Keep assigned concepts; vary their scenarios." : "- Rotate between topics across sessions — avoid the same pattern two days in a row."
  end

  def reinforcement_guidance
    return "- The assigned practice instruction overrides tier annotations. Delivery never resolves a pending practice request." if @adjustments

    <<~TEXT.chomp
      - Reduced-tier concepts: for any concept whose annotation includes `reduced` (alone or as `(reduced, drilled)`), keep the SAME concept and vocabulary — never silently swap in a different, easier concept. Ease the difficulty only: simpler framing, a smaller scenario, more scaffolding/starter code, and a teaching_note that guides more directly toward the key insight (it may name the technique, but not the full answer).
      - Mastery loop: reintroduce every concept listed as "needing reinforcement right now" above (both standard and reduced tiers) with a fresh code example and framing — never a repeat snippet. A concept exits reinforcement only on full mastery: the user's self-rating for that section was "right level"/"too easy" AND the AI rated it "solid"/"strong". Short of that, steady improvement (a better AI rating than last time) still counts as progress — keep reinforcing, and let the tier annotation tell you how hard to pitch it.
      - Drilled concepts: a concept marked `drilled` is one the engineer asked to practise on purpose, not one the ratings flagged. Include it exactly as you would any other concept needing reinforcement, with fresh framing. Its difficulty comes only from its tier annotation and the section's level — `drilled` on its own never eases or raises anything.
    TEXT
  end

  def repeat_guidance
    return "- A scheduled normal retry may repeat its concept; never repeat its scenario or solution." if @adjustments

    <<~TEXT.chomp
      - Concepts most recently rated "too easy" must not repeat within the same week.
      - Concepts most recently rated "right level" have no special weighting.
    TEXT
  end

  def schema_for(kinds)
    label = config[:label]

    sections = kinds.map do |kind|
      fragment = kind.schema_fragment(label: label, file_range: code_review_file_range, mode: @plan.code_review_mode, support_mode: @plan.support_modes[kind.key])
      ReminderGuidance.schema(fragment, kind, @reminders)
    end.join(",\n  ")

    <<~SCHEMA
      {
        #{sections}
      }
    SCHEMA
  end

  def config = LanguagePrompts.for(@language)

  def code_review_file_range
    ExerciseSection::CodeReview.file_range(files: @plan.code_review_files, rung: @kind_rungs.fetch(ExerciseSection::CodeReview.key),
                                           mode: @plan.code_review_mode)
  end

  def kinds_for(only)
    only ? [ only ] : @plan.kinds
  end

  def focus_line(retry_section)
    fallback = "- Priority focus areas: general #{config[:label]} patterns"
    return fallback if retry_section || @plan.assigned_objective?
    return fallback unless @focus_areas.is_a?(Array)

    topic = TrainingFocus.topic_for(@focus_areas)
    if topic
      return "- Optional scenario theme: #{topic}. Use it only when it fits the required artifact, concept, format and difficulty."
    end

    labels = @focus_areas.first(4).grep(String).map { |value| value.first(200) }.reject(&:blank?)
    return fallback if labels.empty?

    "- Optional scenario themes from the learner, when compatible with the planned exercise:\n#{UserText.tagged(labels.join(", "), limit: 200)}"
  end

  def history_text
    return "No assessed performance history is available." if @history.empty?

    @history.map { |h| history_line(h) }.join("\n")
  end

  def history_line(h)
    parts = h[:sections].map do |section|
      concept = section[:concept] ? "→#{section[:concept]}" : ""
      ratings = [ ("self: #{section[:self_rating]}" if section[:self_rating]), "ai: #{section[:ai_rating]}" ].compact
      "#{section[:key]}#{concept} (#{ratings.join(', ')})"
    end
    if (completion = h[:completion])
      parts.unshift("#{completion[:answered]}/#{completion[:total]} answered")
      parts << "skipped: #{completion[:skipped_sections].join(', ')}" if completion[:skipped_sections].any?
    end
    "#{h[:date]}: #{parts.join(' | ')}"
  end

  def delivered_history_text
    @delivered_history.map do |day|
      sections = day[:sections].map do |section|
        [ section[:key], section[:concept], ("framings: #{section[:scenario]}" if section[:scenario]) ].compact.join(" — ")
      end
      "#{day[:date]}: #{sections.join(' | ')}"
    end.join("\n")
  end

  def annotated_concepts(entries)
    entries.any? ? entries.map { |h| annotate_reinforcement(h) }.join(", ") : "none"
  end

  def annotate_reinforcement(entry)
    "#{entry[:concept]} (#{[ entry[:tier], ("drilled" if entry[:drilled]) ].compact.join(', ')})"
  end

  def fourth_planned?(kinds) = @plan.fourth.present? && kinds.any? { |kind| kind.key == @plan.fourth.to_s }

  def fourth_reinforcement_line(kinds)
    return "" unless fourth_planned?(kinds)

    "Concept needing reinforcement in the \"#{@plan.fourth}\" section: #{annotated_concepts(@plan.fourth_reinforcement)}"
  end

  def retention_block(kinds, rungs)
    return "" if @adjustments

    annotated_due_checks = @plan.due_checks.filter_map do |cm|
      @retention_annotation.call(cm, kinds, @language, @plan.code_review_mode, rungs, gotcha: @plan.code_review_gotcha)
    end
    return "" if annotated_due_checks.none?

    <<~RET.chomp

      Retention checks due today: #{annotated_due_checks.join(', ')}
      - These are concepts the engineer previously MASTERED. Each is annotated with the section(s) it may occupy — work it into one of those in the schema below, alongside the reinforcement concepts.
      - Use a completely FRESH scenario for these — a new business domain, new class and method names, a new narrative. Never reuse any framing listed above. This tests whether they retained the idea, not whether they recognize a memorized example.
      - Pitch these at FULL difficulty. Do NOT ease them, add scaffolding, or write a more direct teaching_note the way you would for a `(reduced)` concept — the engineer is not struggling with these, and making them easier defeats the point of checking.
    RET
  end

  def established_block
    return "" if @adjustments || @plan.established.none?

    <<~EST.chomp

      Established concepts (well past first mastery — survived a retention check): #{@plan.established.map(&:concept).join(', ')}
      - If you were already going to select one of these for a section's concept, keep that section's teaching_note minimal (a single short sentence, or an empty string is fine).
      - Pitch at full difficulty — do not ease, simplify, or add scaffolding for these, the same as you would not for a retention check.
      - This is advisory, like every other concept instruction here: it does not force you to select one of these concepts, only shapes the section if you do.
    EST
  end

  def fourth_retention_block(kinds)
    return "" if @adjustments || !fourth_planned?(kinds) || @plan.fourth_due_checks.none?

    <<~RET.chomp

      Retention check due for the "#{@plan.fourth}" section today: #{@plan.fourth_due_checks.map(&:concept).join(', ')} (#{@plan.fourth} bucket).
      - This is a concept the engineer previously MASTERED in this skill. Work it into the "#{@plan.fourth}" section as its concept.
      - Use a completely FRESH scenario — never reuse a prior framing. Pitch at FULL difficulty, no extra scaffolding — the engineer is not struggling with this, making it easier defeats the point of checking.
    RET
  end

  def fourth_established_block(kinds)
    return "" if @adjustments || !fourth_planned?(kinds) || @plan.fourth_established.none?

    <<~EST.chomp

      Established concept for the "#{@plan.fourth}" section (well past first mastery, survived a retention check): #{@plan.fourth_established.map(&:concept).join(', ')}
      - If you were already going to select this for the "#{@plan.fourth}" section's concept, keep the teaching_note minimal and pitch at full difficulty, the same as you would for any other established concept.
    EST
  end

  def ts_guidance
    return "" unless @language == "javascript"

    "- If a section's tagged concept is one of #{ConceptVocabulary::TYPESCRIPT_FLAVORED_CONCEPTS.join(", ")}, write that section's code using real TypeScript syntax and type annotations. Every other section stays plain JavaScript — do not switch the whole set to TypeScript just because one section calls for it.\n"
  end

  def fixed_concept_line(fixed_concept, retry_cause)
    return "" unless fixed_concept

    reason = RetryReasons.line(retry_cause)
    turned_down = reason ? " It was turned down because #{reason}" : ""
    "\n- This section replaces one that was turned down. Its concept must be exactly `#{fixed_concept}`, which the day's plan " \
      "already placed here.#{turned_down} Write a new section for the same concept."
  end

  def shared_concept_line(only)
    only ? "" : shared_concept_guidance(@plan.shared_concept)
  end

  def shared_concept_guidance(concept)
    return "" if concept.nil?

    sections = DailyKinds.shared_pair(@plan.daily_kinds).map(&:key).to_sentence
    "\n- The #{sections} sections share `#{concept}` as their concept today. It is one concept needing reinforcement, looked at from different sides: each section tests it in its own way and its own scenario, following its own rules above."
  end

  def scenario_flavor_guidance(flavor)
    pool    = ScenarioPools::ALL.fetch(flavor)
    flavors = (pool[:domains] - %w[legacy_graphql_maintenance]).map { |d| d.tr("_", " ") }.join(", ")

    [
      "- Prefer drawing each section's business-domain scenario from #{pool[:intro]} like: #{flavors} " \
        "(adapt any flavor to fit the day's stack — e.g. #{pool[:adaptation]}).",
      pool[:rule],
      pool[:legacy]
    ].compact.join(" ")
  end

  def scaffolded_kinds_clause
    ExerciseSection.all.select(&:scaffolded?).map(&:key).to_sentence(last_word_connector: " and ")
  end

  def sections_guidance(kinds, rungs)
    kinds.map { |kind|
      generation_guidance_for(kind, mode: @plan.code_review_mode, source: @plan.code_review_source, rung: rungs[kind],
                                    alongside: (kinds - [ kind ]).map(&:key))
    }.join("\n")
  end

  def generation_guidance_for(kind, mode:, source:, rung:, alongside:)
    language_config = config

    kind.generation_guidance(
      vocabulary:     ConceptVocabulary.selectable_for_section(kind.key, @language, mode: mode, rung: rung,
                                                               gotcha: @plan.code_review_gotcha, featured_concept: @plan.featured_concept),
      label:          language_config[:label],
      mode:           mode,
      artifact:       language_config[:schema_artifact],
      test_framework: language_config[:test_framework],
      source:         source,
      rung:           rung,
      alongside:      alongside,
      file_range:     code_review_file_range,
      code_style:     language_config[:code_style],
      gotcha:         @plan.code_review_gotcha,
      pr_review_target: @plan.pr_review_target,
      support_mode:   @plan.support_modes[kind.key]
    )
  end
end
