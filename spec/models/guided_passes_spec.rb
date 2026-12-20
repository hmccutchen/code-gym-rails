require "rails_helper"

RSpec.describe GuidedPasses do
  let(:user) { User.create!(email: "guided-passes@example.com", language: "ruby_rails") }

  def reviewed(rating, on:, mode: "guided", submitted: true, review: { "rating" => rating }, kind: "system_design")
    exercise = user.daily_exercises.create!(date: on, generated_at: on.to_time, language: "ruby_rails",
      problem_set: { kind => { "title" => "Lunch", "support_mode" => mode } }, section_order: [ kind ])
    DailyResponse.create!(user: user, daily_exercise: exercise, date: on, submitted_at: (on.to_time if submitted),
      answers: { kind => "x" }, ai_review: { kind => review })
  end

  it "counts the newest reviewed Guided sections in a row that got a passing grade, up to the run" do
    [ "solid", "developing", "strong", "solid" ].each_with_index { |rating, days| reviewed(rating, on: Date.new(2026, 12, 1) + days) }

    expect(described_class.for(user)).to include("system_design" => 2)
  end

  it "reads a passing grade as the one DailyResponse favours and stops at the run's length" do
    DailyResponse::AI_RATING_FAVORABLE.cycle.first(5).each_with_index { |rating, days| reviewed(rating, on: Date.new(2026, 12, 1) + days) }

    expect(described_class.for(user)).to include("system_design" => ExerciseSection::SupportModes::GUIDED_PASSES_TO_INDEPENDENT)
  end

  it "skips Independent, unsubmitted and unreviewed sections, and counts an unrated review as not passing" do
    reviewed("beginner", on: Date.new(2026, 12, 1))
    reviewed("solid", on: Date.new(2026, 12, 2))
    reviewed("beginner", on: Date.new(2026, 12, 3), mode: "independent")
    reviewed("beginner", on: Date.new(2026, 12, 4), submitted: false)
    reviewed(nil, on: Date.new(2026, 12, 5), review: nil)
    expect(described_class.for(user)).to include("system_design" => 1)

    reviewed(nil, on: Date.new(2026, 12, 6), review: { "walkthrough" => "Steps" })
    expect(described_class.for(user)).to include("system_design" => 0)
  end

  it "ends the run at a Guided PR Review whose grade was withheld, since it carries no rating" do
    withheld = ExerciseSection::CodeReview::PrReview::Grading.unavailable
    reviewed("solid", on: Date.new(2026, 12, 1), kind: "code_review")
    reviewed(nil, on: Date.new(2026, 12, 2), kind: "code_review", review: withheld)
    reviewed("strong", on: Date.new(2026, 12, 3), kind: "code_review")

    expect(withheld).not_to have_key("rating")
    expect(described_class.for(user)).to include("code_review" => 1)
  end

  it "counts each kind's own Guided sections, so a Debugging run never moves System Design's" do
    [ "solid", "strong", "solid" ].each_with_index { |rating, days| reviewed(rating, on: Date.new(2026, 12, 1) + days, kind: "debugging") }
    reviewed("developing", on: Date.new(2026, 12, 5))

    expect(described_class.for(user)).to include("debugging" => 3, "system_design" => 0)
  end

  it "counts Pattern's and Architecture's Guided sections each on their own" do
    [ "solid", "strong" ].each_with_index { |rating, days| reviewed(rating, on: Date.new(2026, 12, 1) + days, kind: "pattern") }
    reviewed("strong", on: Date.new(2026, 12, 4), kind: "architecture")
    reviewed("solid", on: Date.new(2026, 12, 5), kind: "architecture", mode: "independent")

    expect(described_class.for(user)).to include("pattern" => 2, "architecture" => 1, "system_design" => 0)
  end

  it "counts every offered kind with support variants, with one history query for each" do
    reviewed("solid", on: Date.new(2026, 12, 1))
    reads = []
    record = ->(*, payload) { reads << payload[:sql] if payload[:sql].include?('FROM "daily_responses"') }
    passes = ActiveSupport::Notifications.subscribed(record, "sql.active_record") { described_class.for(user) }

    expect(passes.keys).to eq(%w[code_review pattern architecture system_design debugging])
    expect(reads.size).to eq(passes.size)
  end
end
