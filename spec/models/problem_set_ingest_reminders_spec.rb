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

  it "never shows a kept claim to the judge" do
    section = ingest(%w[R1]).problem_set.fetch("pattern")

    expect(SectionJudgePrompt.visible(ExerciseSection::Pattern, section)).not_to have_key("reminders_used")
  end
end
