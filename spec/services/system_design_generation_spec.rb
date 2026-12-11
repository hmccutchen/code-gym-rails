require "rails_helper"

RSpec.describe "Generating a System Design section through the fake provider" do
  include AuthHelpers

  let(:user) { create_fake_provider_user }

  def generate(**context)
    capture = PracticeGeneration.capture(user, date: Date.current).merge(requested_kind: "system_design", **context)
    AiService.for(user).generate_judged_exercise(user, language: "ruby_rails", schedule_context: capture)
  end

  def section(**context) = generate(**context).problem_set.fetch("system_design")

  it "delivers a Guided section at junior and an Independent one above it, by the rung's default" do
    user.update!(skill_level: "junior")
    guided = section
    expect(guided).to include("support_mode" => "guided", "pitched_at" => "junior")
    expect(guided["parts"].last["id"]).to eq("synthesis")
    expect(guided.dig("answer_key", "parts")).to be_present

    user.update!(skill_level: "senior")
    independent = section
    expect(independent).to include("support_mode" => "independent", "pitched_at" => "senior")
    expect(independent).not_to include("parts")
  end

  it "delivers the mode requested in Add over the default and the standing choice" do
    user.update!(skill_level: "senior", section_kind_variants: { "system_design" => "system_design_independent" })

    expect(section(requested_variant: "system_design_guided")).to include("support_mode" => "guided", "pitched_at" => "senior")
  end

  it "follows the standing choice when nothing else decides" do
    user.update!(skill_level: "senior", section_kind_variants: { "system_design" => "system_design_guided" })

    expect(section).to include("support_mode" => "guided")
  end

  def reviewed_guided(rating, on:)
    exercise = user.daily_exercises.create!(date: on, generated_at: on.to_time, language: "ruby_rails",
      problem_set: { "system_design" => { "title" => "Lunch", "support_mode" => "guided", "pitched_at" => "junior" } },
      section_order: [ "system_design" ])
    DailyResponse.create!(user: user, daily_exercise: exercise, date: on, submitted_at: on.to_time,
      answers: { "system_design" => "x" }, ai_review: { "system_design" => { "rating" => rating } })
  end

  it "switches a junior from Guided to Independent after three passing Guided sections in a row" do
    user.update!(skill_level: "junior")
    [ "beginner", "solid", "strong", "solid" ].each_with_index { |rating, days| reviewed_guided(rating, on: Date.current - 10 + days) }

    expect(section).to include("support_mode" => "independent", "pitched_at" => "junior")
  end

  it "keeps a junior Guided while any of the last three Guided sections fell short" do
    user.update!(skill_level: "junior")
    [ "solid", "developing", "strong", "solid" ].each_with_index { |rating, days| reviewed_guided(rating, on: Date.current - 10 + days) }

    expect(section).to include("support_mode" => "guided")
  end

  it "makes a section the plan targets Independent, even at junior with a standing Guided choice" do
    user.update!(skill_level: "junior", section_kind_variants: { "system_design" => "system_design_guided" })
    user.concept_masteries.create!(concept: "failure_recovery", language: "system_design", tier: :standard,
      mastered_at: 1.month.ago, retention_interval_days: 7, next_retention_check_on: Date.yesterday)

    judged = generate
    expect(judged.problem_set.fetch("system_design")).to include("support_mode" => "independent")
  end
end
