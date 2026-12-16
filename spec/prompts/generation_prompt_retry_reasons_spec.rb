require "rails_helper"

RSpec.describe GenerationPrompt::RetryReasons do
  let(:snapshot_dir) { Rails.root.join("spec/fixtures/retry_reason_snapshots") }
  let(:user) { User.new(email: "retry@example.com", skill_level: "senior") }

  def retry_line(cause)
    prompt = render_generation_prompt(user, "ruby_rails", only: ExerciseSection::Pattern, fixed_concept: "service_objects",
                                      pattern: :pattern, retry_cause: cause)
    prompt[/^- This section replaces .*$/]
  end

  it "has one line for each judge principle, each kind's refusal or the failures it names, and each Debugging judge defect, and nothing else" do
    refusals = ExerciseSection.all.flat_map do |kind|
      kind.refusal_codes.flat_map do |code|
        failures = kind.refusal_failures[code]
        failures ? failures.map { |failure| "#{kind.key}.#{code}.#{failure}" } : [ "#{kind.key}.#{code}" ]
      end
    end
    defects = ExerciseSection::Debugging::Judgment::DEFECTS.keys.map { |defect| "debugging.#{defect}" }

    expect(described_class::LINES.keys).to contain_exactly(*JudgeVerdict::PRINCIPLES, *refusals, *defects)
  end

  it "names the Guided hint in each Debugging defect line the Guided judge files a leaking hint under" do
    hint_defects = ExerciseSection::Debugging::Judgment::DEFECTS.keys.select { |defect| DebuggingPrompt::GUIDED_LINE.include?(defect) }

    expect(hint_defects).to be_present
    hint_defects.each { |defect| expect(described_class::LINES.fetch("debugging.#{defect}")).to include("hint") }
  end

  it "names the step length limit in each Guided kind's unusable-steps line, read from the kind's settings" do
    guided_kinds = ExerciseSection.all.select { |kind| kind.singleton_class.include?(ExerciseSection::GuidedSteps::Kind) }

    expect(guided_kinds.map(&:key)).to contain_exactly("code_review", "pattern", "architecture", "system_design")
    guided_kinds.each do |kind|
      expect(described_class::LINES.fetch("#{kind.key}.parts_unusable"))
        .to include("ran past #{kind.guided_steps.short_text_length} characters")
      expect(described_class::LINES.fetch("#{kind.key}.parts_unusable")).not_to include(kind.guided_steps.short_text_target.to_s)
    end
  end

  it "names the boundary's own length limit in System Design's list and reference design lines" do
    short = ExerciseSection::SystemDesign::MAX_SHORT_TEXT_LENGTH

    expect(described_class::LINES.fetch("system_design.requirements_unusable")).to include("ran past #{short} characters")
    expect(described_class::LINES.fetch("system_design.constraints_unusable")).to include("ran past #{short} characters")
    expect(described_class::LINES.fetch("system_design.answer_key_incomplete")).to include("ran past #{PlantedKey::MAX_LENGTH} characters")
  end

  it "builds each Guided unusable-steps line from whether the config allows choices" do
    guided_configs = [ ExerciseSection::Pattern, ExerciseSection::Architecture, ExerciseSection::SystemDesign ].map(&:guided_steps)

    guided_configs.flat_map { |config| [ config, config.with(choices: !config.choices) ] }.each do |config|
      line = described_class.guided_parts_unusable(config)

      expect(line.include?("an option")).to eq(config.choices)
      expect(line.include?("offered options to choose from")).to eq(!config.choices)
      expect(line).to include("ran past #{config.short_text_length} characters")
      expect(line.include?(%(hidden "why" ran past #{config.key_text_length} characters))).to eq(config.choices)
    end
  end

  it "builds Code Review's unusable-steps line with the shared builder, naming the step order its config declares" do
    line = described_class::LINES.fetch("code_review.parts_unusable")

    expect(line).to eq(described_class.guided_parts_unusable(ExerciseSection::CodeReview.guided_steps))
    expect(line).to include("step 1 offered options or step 2 or 3 offered none")
  end

  describe "a PR Review refusal's failed check" do
    let(:pr_review) { ExerciseSection::CodeReview::PrReview }
    let(:failure_lines) do
      pr_review::FAILURES.flat_map { |code, failures| failures.map { |failure| described_class::LINES.fetch("code_review.#{code}.#{failure}") } }
    end

    it "gives every failure name a line, and no line names a private case, so none differs by the case requested" do
      expect(failure_lines.size).to eq(pr_review::FAILURES.values.sum(&:size))
      failure_lines.each { |line| expect(line).not_to match(/\b(?:#{pr_review::CASES.join('|')})\b/) }
    end

    it "names each length and count limit from the constant its check reads" do
      lines = described_class::LINES.select { |cause, _| cause.start_with?("code_review.pr_review_") }.transform_keys { |cause| cause.split(".").last }

      { "scenario_unusable" => pr_review::MAX_SCENARIO_LENGTH, "question_unusable" => pr_review::MAX_QUESTION_LENGTH,
        "concept_unusable" => pr_review::MAX_REQUIREMENT_LENGTH, "requirements_unusable" => pr_review::MAX_REQUIREMENT_LENGTH,
        "reason_unusable" => pr_review::MAX_REASON_LENGTH, "evidence_quote_unusable" => pr_review::MAX_QUOTE_LENGTH,
        "behavior_outcome_unusable" => pr_review::MAX_OUTCOME_LENGTH }.each do |failure, limit|
        expect(lines.fetch(failure)).to include("ran past #{limit} characters")
      end
      expect(lines.fetch("requirements_unusable")).to include("#{pr_review::REQUIREMENT_COUNT.min} to #{pr_review::REQUIREMENT_COUNT.max}")
      expect(lines.fetch("evidence_count_wrong")).to include("#{pr_review::EVIDENCE_COUNT.min} to #{pr_review::EVIDENCE_COUNT.max}")
    end

    it "states the path rule from the wording PATH_PATTERN keeps beside it" do
      expect(described_class::LINES.fetch("code_review.pr_review_artifact_invalid.files_invalid")).to include(pr_review::PATH_RULE)
    end

    it "names every way the short text check refuses a value, as the path line does" do
      %w[scenario_unusable question_unusable concept_unusable requirements_unusable].map { |failure| "pr_review_artifact_invalid.#{failure}" }
        .concat(%w[reason_unusable evidence_quote_unusable behavior_outcome_unusable].map { |failure| "pr_review_key_invalid.#{failure}" })
        .each do |cause|
          expect(described_class::LINES.fetch("code_review.#{cause}")).to include("was blank, was not text,", "a line break or another control character")
        end
    end
  end

  it "gives no reason when none was recorded, only a new section for the same concept" do
    [ nil, "not_a_recorded_cause" ].each do |cause|
      line = retry_line(cause)

      expect(line).to include("`service_objects`", "Write a new section for the same concept.")
      expect(line).not_to include("because", "wording alone")
    end
  end

  described_class::LINES.each_key do |cause|
    it "states the #{cause} reason as its recorded line" do
      line = retry_line(cause)
      path = snapshot_dir.join("#{cause}.txt")
      File.write(path, "#{line}\n") if ENV["UPDATE_PROMPT_SNAPSHOTS"]

      expect(line).to include(described_class::LINES.fetch(cause))
      expect(path).to exist
      expect("#{line}\n").to eq(File.read(path))
    end
  end

  it "keeps no snapshot for a cause the table no longer has" do
    expect(Dir.children(snapshot_dir).sort).to eq(described_class::LINES.keys.map { |cause| "#{cause}.txt" }.sort)
  end
end
