require "rails_helper"

RSpec.describe "Generating a System Design section through the fake provider" do
  include AuthHelpers
  include FindingSourceFixtures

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

  context "with a scheduled System Design finding" do
    let(:source) { FindingSource.for(finding_source_response(user, date: Date.yesterday, kind: "system_design"), "system_design") }
    let(:quote) { "may send the same event again" }
    let(:service) { AiService.for(user) }
    let(:judged) { [] }
    let(:references) { [] }

    before do
      user.update!(skill_level: "junior", section_kind_variants: { "system_design" => "system_design_guided" })
      FindingPractice.create!(source.to_h.slice(*FindingPractice::SOURCE_FIELDS).merge(
        source_response_id: source.response_id, status: "scheduled", scheduled_at: 1.minute.ago))
      allow(AiService).to receive(:for).and_return(service)
      allow(service).to receive(:fresh_service).and_return(service)
      allow(service).to receive(:call).and_wrap_original do |original, request|
        next original.call(request) unless request.purpose == "judge_section" && request.sensitive?
        if JSON.parse(request.prompt).key?("public_task")
          references << request
          next original.call(request)
        end

        judged << request
        verdict = { "status" => "keep", "criterion" => source.criterion, "artifact_quote" => quote }
        { text: verdict.to_json, input_tokens: 0, output_tokens: 0, model: "fake", cache_read_tokens: 0, cache_write_tokens: 0 }
      end
    end

    it "plants it on an Independent section, over a junior's standing Guided choice" do
      context = PracticeGeneration.capture(user, date: Date.current)
      result = AiService.for(user).generate_judged_exercise(user, language: "ruby_rails", schedule_context: context)
      section = result.problem_set.fetch("system_design")

      expect(section).to include("support_mode" => "independent", "concept" => source.concept)
      expect(result.finding_target).to include("criterion" => source.criterion, "artifact_quote" => quote,
        "artifact_digest" => FindingCriterion.digest(section))
      expect(JSON.parse(references.sole.prompt).fetch("reference")).to eq(PlantedKey.read!(section))
      shown = JSON.parse(judged.sole.prompt).fetch("proposed_exercise")
      expect(shown).to include("functional_requirements", "constraints")
      expect(shown).not_to include("answer_key")
    end
  end
end
