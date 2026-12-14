require "rails_helper"

RSpec.describe "Generating a Pattern or Architecture section through the fake provider" do
  include AuthHelpers

  let(:user) { create_fake_provider_user }

  [
    { kind: "pattern", concept: "service_objects", bucket: "ruby_rails" },
    { kind: "architecture", concept: "service_boundaries", bucket: "architecture" }
  ].each do |row|
    kind = row.fetch(:kind)

    describe kind do
      def generate(kind, **context)
        capture = PracticeGeneration.capture(user, date: Date.current).merge(requested_kind: kind, **context)
        AiService.for(user).generate_judged_exercise(user, language: "ruby_rails", schedule_context: capture)
      end

      def section(kind, **context) = generate(kind, **context).problem_set.fetch(kind)

      def reviewed_guided(kind, rating, on:)
        exercise = user.daily_exercises.create!(date: on, generated_at: on.to_time, language: "ruby_rails",
          problem_set: { kind => { "title" => "Lunch", "support_mode" => "guided", "pitched_at" => "junior" } },
          section_order: [ kind ])
        DailyResponse.create!(user: user, daily_exercise: exercise, date: on, submitted_at: on.to_time,
          answers: { kind => "x" }, ai_review: { kind => { "rating" => rating } })
      end

      it "delivers a stored Guided section with steps to a junior with no passes" do
        user.update!(skill_level: "junior")
        guided = section(kind)

        expect(guided).to include("support_mode" => "guided", "pitched_at" => "junior")
        expect(guided["parts"].size).to be > 1
        expect(guided["parts"].last["id"]).to eq("synthesis")
        expect(guided).not_to include("synthesis", "answer_scaffold")
      end

      it "delivers an Independent section above junior, by the rung's default" do
        user.update!(skill_level: "senior")

        expect(section(kind)).to include("support_mode" => "independent", "pitched_at" => "senior")
        expect(section(kind)).not_to include("parts")
      end

      it "delivers the mode requested in Add over the default and the standing choice" do
        user.update!(skill_level: "senior", section_kind_variants: { kind => "#{kind}_independent" })

        expect(section(kind, requested_variant: "#{kind}_guided")).to include("support_mode" => "guided", "pitched_at" => "senior")
      end

      it "follows the standing choice when nothing else decides" do
        user.update!(skill_level: "senior", section_kind_variants: { kind => "#{kind}_guided" })

        expect(section(kind)).to include("support_mode" => "guided")
      end

      it "switches a junior from Guided to Independent after three passing Guided sections in a row" do
        user.update!(skill_level: "junior")
        [ "beginner", "solid", "strong", "solid" ].each_with_index { |rating, days| reviewed_guided(kind, rating, on: Date.current - 10 + days) }

        expect(section(kind)).to include("support_mode" => "independent", "pitched_at" => "junior")
      end

      it "keeps a junior Guided while any of the last three Guided sections fell short" do
        user.update!(skill_level: "junior")
        [ "solid", "developing", "strong", "solid" ].each_with_index { |rating, days| reviewed_guided(kind, rating, on: Date.current - 10 + days) }

        expect(section(kind)).to include("support_mode" => "guided")
      end

      it "makes a section the plan targets Independent, even at junior with a standing Guided choice" do
        user.update!(skill_level: "junior", section_kind_variants: { kind => "#{kind}_guided" })
        user.concept_masteries.create!(concept: row.fetch(:concept), language: row.fetch(:bucket), tier: :standard,
          mastered_at: 1.month.ago, retention_interval_days: 7, next_retention_check_on: Date.yesterday)

        expect(section(kind)).to include("support_mode" => "independent")
      end
    end
  end
end
