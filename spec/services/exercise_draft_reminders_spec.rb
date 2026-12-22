require "rails_helper"

# Every shape a reminder offer can land on, drafted and retried through the real prompt and boundary.
RSpec.describe ExerciseDraft, "saved reminders on every section shape" do
  let(:user) { User.create!(email: "reminder-shapes@example.com", skill_level: "mid_level") }
  let(:prompts) { [] }

  code_review_modes = {
    "single file"          => { code_review_files: :single },
    "multi-file"           => { code_review_files: :multi },
    "PR Review acceptable" => { code_review_mode: :pr_review, code_review_files: :multi, pr_review_target: "acceptable" },
    "PR Review flawed"     => { code_review_mode: :pr_review, code_review_files: :multi, pr_review_target: "flawed" }
  }

  shapes = ExerciseSection.all.flat_map do |kind|
    modes = kind == ExerciseSection::CodeReview ? code_review_modes : { "" => {} }
    supports = kind.support_variants.map(&:mode).presence || [ nil ]
    modes.to_a.product(supports).map do |(mode, plan), support|
      [ [ kind.key, mode, support ].compact_blank.join(", "), kind, plan.merge(support_modes: { kind.key => support }.compact) ]
    end
  end

  def day_of(kind, **plan)
    slot, = ExerciseSection.layout(daily: DailyKinds::DEFAULT).find { |_, kinds| kinds.include?(kind) }
    plan_for(rotation: { slot => kind.key }, selected_kinds: [ kind ], size: DaySize::Decision.new(count: 1, reason: :setting, setting: 1, gate: nil), **plan)
  end

  def provider(kind, results, claim)
    ExerciseDraft::Provider.new(
      prompt: ->(person, language, **options) { GenerationPrompt.new(person, language, **options, retention_annotation: generation_retention_annotation) },
      generate: lambda { |*, text, **, &reader|
        prompts << text
        reply = JSON.parse(FakeService::REPLIES.fetch("generate_exercise").call(text))
        reply.each_value { |section| section.merge!("reminders_used" => claim) } if claim
        srand(1) # The boundary shuffles Parsons blocks and Guided options, so each ingest starts from one seed.
        results << reader.call(reply.slice(kind.key))
        results.last
      },
      record_suggestion: ->(_) { }
    )
  end

  def saved_for(kind, section)
    base = { concept: section.fetch("concept"), bucket: ConceptBucket.for(kind.key, "ruby_rails"), label: "Saved.", expires_on: Date.current }
    [ { **base, id: 1, kind: "misconception", term: nil }, { **base, id: 2, kind: "term", term: section.fetch("question")[/\w{5,}/] } ]
  end

  def ingested(kind, plan, reminders:, claim:)
    allow(DailyPlan).to receive(:for).and_return(plan)
    results = []
    context = PracticeGeneration.capture(user, date: Date.current).merge(reminders: reminders)
    draft = described_class.call(user, language: "ruby_rails", provider: provider(kind, results, claim), schedule_context: context)
    described_class.retry_section(draft, kind, results.first.problem_set.dig(kind.key, "concept"), provider: provider(kind, results, claim))
    [ draft, *results ]
  end

  shapes.each do |name, kind, options|
    it "shows the field and ingests an empty and a populated claim like a section without one: #{name}" do
      plan = day_of(kind, **options)
      _, *plain = ingested(kind, plan, reminders: [], claim: nil)
      saved = saved_for(kind, plain.first.problem_set.fetch(kind.key))
      prompts.clear

      { [] => nil, %w[R1 R2] => %w[R1 R2] }.each do |claim, kept|
        draft, *results = ingested(kind, plan, reminders: saved, claim: claim)

        expect(draft.reminders.entries.size).to eq(2)
        expect(results.map(&:unusable_sections)).to eq(plain.map(&:unusable_sections)).and all(be_empty)
        expect(results.map { |result| result.problem_set.dig(kind.key, "reminders_used") }).to eq([ kept, kept ])
        expect(results.map { |result| result.problem_set.fetch(kind.key).except("reminders_used") })
          .to eq(plain.map { |result| result.problem_set.fetch(kind.key) })
      end
      expect(prompts.size).to eq(4)
      expect(prompts).to all(match(/^ *"#{kind.key}": \{\n.*^ *"reminders_used": \["string/m)
        .and(match(/^ *"question": *"/)).and(match(/^ *"scenario": *"/)))
    end
  end

  it "covers every kind, each Code Review mode and both support modes" do
    expect(shapes.map(&:second).uniq).to eq(ExerciseSection.all)
    expect(shapes.map(&:first)).to include("code_review, PR Review flawed, guided", "code_review, multi-file, independent", "pattern, guided")
  end
end
