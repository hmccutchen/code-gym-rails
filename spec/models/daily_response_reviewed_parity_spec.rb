require "rails_helper"

RSpec.describe DailyResponse, ".reviewed" do
  let(:user) { User.create!(email: "reviewed-parity@example.com", language: "ruby_rails") }

  let(:stored_shapes) do
    {
      "SQL NULL" => nil,
      "JSON null" => :json_null,
      "empty object" => {},
      "object" => { "code_review" => { "rating" => "solid" } },
      "empty array" => [],
      "array" => [ "listed" ],
      "empty string" => "",
      "string" => "flattened",
      "zero" => 0,
      "number" => 3,
      "false" => false,
      "true" => true
    }
  end

  def respond(day, shape)
    exercise = DailyExercise.create!(user: user, date: Date.new(2026, 3, 1) + day, problem_set: { "code_review" => { "question" => "Q" } },
                                     generated_at: Time.current)
    response = user.daily_responses.create!(daily_exercise: exercise, date: exercise.date, submitted_at: Time.current,
                                            ai_review: shape == :json_null ? nil : shape)
    described_class.where(id: response.id).update_all("ai_review = 'null'::jsonb") if shape == :json_null
    response.reload
  end

  it "selects exactly the responses #reviewed? accepts, for every stored shape" do
    responses = stored_shapes.each_with_index.to_h { |(label, shape), day| [ label, respond(day, shape) ] }

    expected = responses.select { |_label, response| response.reviewed? }.keys
    selected = responses.select { |_label, response| described_class.reviewed.exists?(response.id) }.keys

    expect(selected).to match_array(expected)
  end
end
