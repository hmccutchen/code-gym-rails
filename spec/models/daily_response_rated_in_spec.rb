require "rails_helper"

RSpec.describe DailyResponse, ".rated_in" do
  let(:user) { User.create!(email: "rated-in@example.com", language: "ruby_rails") }
  let(:structured) { %(#{StructuredAnswer::PREFIX}{"approach":"A worked answer."}) }
  let(:answers) do
    Hash.new("First line\nA worked answer.").merge("parsons_problem" => "#{ExerciseSection::ParsonsProblem::ANSWER_PREFIX}0,1",
      "system_design" => structured, "debugging" => structured)
  end
  let(:valid) { ConceptMastery::AI_RATING_RANK.keys.to_h { |rating| [ :"rated_#{rating}", { "rating" => rating } ] } }
  let(:malformed) do
    { unknown_grade: { "rating" => "excellent" }, scalar: "developing", array_grade: { "rating" => [ "solid" ] },
      numeric_grade: { "rating" => 2 }, null_grade: { "rating" => nil }, ungraded: { "missed" => [ "x" ] },
      empty: {}, absent: nil }
  end

  def respond(offset, kind, section_review, answered: true)
    exercise = user.daily_exercises.create!(date: Date.current - offset, generated_at: Time.current,
      section_order: ExerciseSection.find(kind).offered? ? nil : [ kind ],
      problem_set: { kind => { "concept" => "memoization", "blocks" => %w[a b], "parts" => [ { "id" => "approach" } ] } })
    user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
      answers: answered ? { kind => answers[kind] } : {}, ai_review: { kind => section_review, "other" => { "rating" => "solid" } })
  end

  it "keeps every day assessed_sections counts for a kind, for every kind and malformed review shape" do
    cases = ExerciseSection.keys.product(valid.merge(malformed).to_a, [ true, false ])
    rows = cases.each_with_index.map do |(kind, (label, review), answered), offset|
      { kind: kind, graded: valid.key?(label), answered: answered, id: respond(offset, kind, review, answered: answered).id }
    end
    responses = user.daily_responses.submitted.reviewed.preload(:daily_exercise).to_a

    ExerciseSection.keys.each do |kind|
      graded = rows.select { |row| row[:kind] == kind && row[:graded] }
      assessed = responses.select { |response| response.assessed_sections.include?(kind) }.map(&:id)
      rated = user.daily_responses.rated_in([ kind ]).ids
      expect(assessed).to match_array(graded.select { |row| row[:answered] }.pluck(:id)), "#{kind} fixture is not assessed"
      expect(rated).to include(*assessed), "#{kind} lost an assessed day"
      expect(rated).to match_array(graded.pluck(:id)), "#{kind} let a malformed or other-kind grade through"
    end
    expect(user.daily_responses.rated_in(ExerciseSection.keys.first(2)).count).to eq(valid.size * 2 * 2)
  end
end
