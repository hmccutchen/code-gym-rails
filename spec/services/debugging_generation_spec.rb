require "rails_helper"

RSpec.describe "Generating a Debugging section through the fake provider" do
  include AuthHelpers

  let(:user) { create_fake_provider_user }

  def generate(**context)
    capture = PracticeGeneration.capture(user, date: Date.current).merge(requested_kind: "debugging", **context)
    AiService.for(user).generate_judged_exercise(user, language: "ruby_rails", schedule_context: capture)
  end

  def section(**context) = generate(**context).problem_set.fetch("debugging")

  it "delivers a Guided section at junior and an Independent one at mid-level, by the rung's default" do
    user.update!(skill_level: "junior")
    guided = section
    expect(guided).to include("support_mode" => "guided", "pitched_at" => "junior")
    expect(guided["hint"]).to be_present
    expect(guided.dig("answer_key", "stages")).to all(include("hint"))

    user.update!(skill_level: "mid_level")
    independent = section
    expect(independent).to include("support_mode" => "independent", "pitched_at" => "mid_level")
    expect(independent).not_to include("hint")
    expect(independent.dig("answer_key", "stages")).to all(satisfy { |stage| !stage.key?("hint") })
  end

  it "delivers the mode requested in Add over the default and the standing choice" do
    user.update!(skill_level: "mid_level", section_kind_variants: { "debugging" => "debugging_independent" })

    expect(section(requested_variant: "debugging_guided")).to include("support_mode" => "guided", "pitched_at" => "mid_level")
  end

  it "follows the standing choice when nothing else decides" do
    user.update!(skill_level: "senior", section_kind_variants: { "debugging" => "debugging_guided" })

    expect(section).to include("support_mode" => "guided")
  end

  it "makes a section the plan targets for a retention check Independent, even at junior with a standing Guided choice" do
    user.update!(skill_level: "junior", section_kind_variants: { "debugging" => "debugging_guided" })
    clue = ConceptVocabulary::DEBUGGING_CONCEPTS.first
    user.concept_masteries.create!(concept: clue, language: "debugging", tier: :standard,
      mastered_at: 1.month.ago, retention_interval_days: 7, next_retention_check_on: Date.current - 10)

    expect(section).to include("support_mode" => "independent")
  end
end
