require "rails_helper"

RSpec.describe ProblemSetIngest do
  let(:offer) do
    ReminderOffer.new("pattern", [
      { id: 1, kind: "misconception", concept: "memoization", bucket: "ruby_rails", term: nil, label: "Said a cached value updates itself.", expires_on: Date.new(2026, 12, 30) },
      { id: 2, kind: "term", concept: "memoization", bucket: "ruby_rails", term: "stale read", label: "Asked what a stale read is.", expires_on: Date.new(2026, 12, 30) }
    ])
  end

  def ingest(claim, reminders: offer, concept: "memoization", question: "When does a stale read reach the page?", others: {})
    section = { "concept" => concept, "question" => question, "reminders_used" => claim }
    described_class.call({ "pattern" => section, **others }, language: "ruby_rails", expected_keys: [ "pattern" ], daily: DailyKinds::DEFAULT, reminders: reminders)
  end

  def kept(...) = ingest(...).problem_set.fetch("pattern")["reminders_used"]

  it "keeps the offered references the section delivers" do
    expect(kept(%w[R1 R2])).to eq(%w[R1 R2])
    expect(kept(%w[R2 R2 R8])).to eq(%w[R2])
  end

  it "ignores a malformed claim without refusing the section" do
    [ nil, "R1", { "R1" => true }, [ [ "R1" ], 4 ], [] ].each do |claim|
      result = ingest(claim)

      expect(result.unusable_sections).to be_empty
      expect(result.problem_set.fetch("pattern")).to include("concept" => "memoization").and(satisfy { |section| !section.key?("reminders_used") })
    end
  end

  it "ignores a misconception on another concept, one off the vocabulary, and a term that never appears" do
    expect(kept(%w[R1], concept: "service_objects")).to be_nil
    expect(kept(%w[R1], concept: "made_up")).to be_nil
    expect(kept(%w[R2], question: "When is it stale?")).to be_nil
  end

  it "strips a claim from every section when nothing was offered, and from a section with no offer" do
    expect(kept(%w[R1], reminders: nil)).to be_nil

    other = { "challenge" => { "concept" => "memoization", "question" => "Build it", "reminders_used" => %w[R1] } }
    expect(ingest(%w[R1], others: other).problem_set.fetch("challenge")).not_to have_key("reminders_used")
  end

  describe "a section whose kind refuses fields it does not know" do
    let(:offer) do
      ReminderOffer.new("code_review", [
        { id: 3, kind: "concept", concept: "service_objects", bucket: "ruby_rails", term: nil, label: "Unsure about service objects.", expires_on: Date.new(2026, 12, 30) }
      ])
    end

    def ingest_pr_review(reminders:, **claim)
      section = FakeService::PrReview.section("flawed").merge(claim.stringify_keys)
      described_class.call({ "code_review" => section }, language: "ruby_rails", expected_keys: [ "code_review" ], daily: DailyKinds::DEFAULT,
        code_review_mode: :pr_review, code_review_files: 2..2, pitched_at: { "code_review" => "mid_level" }, pr_review_target: "flawed", reminders: reminders)
    end

    it "takes the claim off an offered PR Review before its field check, empty or populated" do
      plain = ingest_pr_review(reminders: nil).problem_set.fetch("code_review")

      expect(ingest_pr_review(reminders: offer, reminders_used: []).problem_set.fetch("code_review")).to eq(plain)
      expect(ingest_pr_review(reminders: offer, reminders_used: %w[R1]).problem_set.fetch("code_review")).to eq(plain.merge("reminders_used" => %w[R1]))
    end

    it "still refuses the field when no reminder was offered to the section" do
      [ nil, ReminderOffer.new("pattern", []) ].each do |reminders|
        expect { ingest_pr_review(reminders: reminders, reminders_used: []) }
          .to raise_error(ProviderError::UnusableSectionError) { |error| expect(error.failure).to eq("unexpected_field") }
      end
    end
  end

  it "checks a term against the scenario the server put in place of the provider's" do
    source = RealSource::APPLICATION_CODE.first
    word = source.scenario[/\w{5,}/]
    entries = [ word, "zeppelin" ].map.with_index(1) do |term, id|
      { id: id, kind: "term", concept: "memoization", bucket: "ruby_rails", term: term, label: "Asked.", expires_on: Date.new(2026, 12, 30) }
    end
    section = { "concept" => "memoization", "question" => "Why?", "snippet" => "x = 1", "scenario" => "A zeppelin hangar.", "reminders_used" => %w[R1 R2] }
    result = described_class.call({ "code_review" => section }, language: "ruby_rails", expected_keys: [ "code_review" ], daily: DailyKinds::DEFAULT,
      code_review_source: source, reminders: ReminderOffer.new("code_review", entries))

    expect(result.problem_set.dig("code_review", "reminders_used")).to eq(%w[R1])
  end

  it "never shows a kept claim to the judge" do
    section = ingest(%w[R1]).problem_set.fetch("pattern")

    expect(SectionJudgePrompt.visible(ExerciseSection::Pattern, section)).not_to have_key("reminders_used")
  end
end
