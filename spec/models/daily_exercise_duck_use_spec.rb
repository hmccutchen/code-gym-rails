require "rails_helper"

RSpec.describe DailyExercise, "#duck_use_by_section" do
  include AuthHelpers

  let(:user) { create_user_with_key }
  let(:exercise) do
    DailyExercise.create!(user: user, date: Date.current, generated_at: Time.current, language: "ruby_rails",
      section_order: %w[code_review pattern],
      problem_set: { "code_review" => { "question" => "Find the bug", "snippet" => "def a; end" },
                     "pattern" => { "question" => "Explain the pattern." },
                     "challenge" => { "question" => "Not active." } })
  end

  def append(section, version)
    DuckThread.append!(exercise, section, message: "stuck", answer: "What runs first?",
                       expected_version: version, expected_scope: exercise.draft_scope)
  end

  it "is empty when no thread is stored" do
    expect(exercise.duck_use_by_section).to eq({})
  end

  it "returns the plain turn and clear numbers for each active section" do
    append("code_review", 0)
    append("code_review", 1)
    DuckThread.clear!(exercise, "code_review", expected_scope: exercise.draft_scope)
    append("code_review", 3)

    expect(exercise.duck_use_by_section).to eq("code_review" => { turns: 1, cleared: 1 }, "pattern" => { turns: 0, cleared: 0 })
  end

  it "leaves out a section that is not active" do
    DuckThread.create!(user: user, daily_exercise: exercise, draft_scope: exercise.draft_scope,
                       threads: { "challenge" => { "turns" => [ { "role" => "user", "content" => "hi" } ], "version" => 1 } })

    expect(exercise.duck_use_by_section.keys).to contain_exactly("code_review", "pattern")
    expect(exercise.duck_use_by_section.values).to all(eq(turns: 0, cleared: 0))
  end

  it "reads a thread written for an earlier draft scope as unused" do
    DuckThread.create!(user: user, daily_exercise: exercise, draft_scope: "#{exercise.draft_scope}-old",
                       threads: { "pattern" => { "turns" => [ { "role" => "user", "content" => "hi" } ], "version" => 1, "cleared" => 2 } })

    expect(exercise.duck_use_by_section).to eq("code_review" => { turns: 0, cleared: 0 }, "pattern" => { turns: 0, cleared: 0 })
  end

  it "reads zero after Start over" do
    append("pattern", 0)
    response = DailyResponse.create!(user: user, daily_exercise: exercise, date: exercise.date, answers: { "pattern" => "x" })
    expect(exercise.start_over!(response_id: response.id)).to eq(:cleared)

    expect(exercise.reload.duck_use_by_section.values).to all(eq(turns: 0, cleared: 0))
  end

  it "reads the stored row outside the query cache, which a controller has on" do
    append("pattern", 0)
    expect(DuckThread).to receive(:uncached).and_call_original

    expect(exercise.duck_use_by_section).to include("pattern" => { turns: 1, cleared: 0 })
  end
end
