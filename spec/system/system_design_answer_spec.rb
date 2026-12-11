require "rails_helper"

# The steps write one stored answer through a Stimulus controller, which only a real browser runs.
RSpec.describe "Answering a Guided System Design section", type: :system do
  let(:synthesis) { "The server owns the 11:00 cutoff & the list, so a browser can't skip it." }

  def create_guided_set(user)
    result = ProblemSetIngest.call({ "system_design" => FakeService::SystemDesign::GUIDED.deep_dup }, language: "ruby_rails",
      expected_keys: [ "system_design" ], daily: DailyKinds::DEFAULT, pitched_at: { "system_design" => "junior" },
      support_modes: { "system_design" => "guided" })
    user.daily_exercises.create!(date: Date.current, generated_at: Time.current, language: "ruby_rails", problem_set: result.problem_set,
      section_order: [ "system_design" ], plan_notes: { "daily_kinds" => DailyKinds::DEFAULT.map(&:key), "size" => 1 })
  end

  def hidden_answer = find("textarea[data-field='system_design']", visible: :all)

  it "saves the picked options and written steps as one structured answer and restores them on reload" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      exercise = create_guided_set(user)
      section = exercise.problem_set.fetch("system_design")
      best = section.dig("answer_key", "parts", "part_1", "best")
      best_text = ExerciseSection::SystemDesign::Parts.option_text(section["parts"].first, best)
      visit_as(user)
      wait_for_js

      expect(page).not_to have_text(section.dig("answer_key", "reference_design"))
      expect(page).not_to have_text(FakeService::SystemDesign::GUIDED["parts"].first["why"])
      choose(best_text)
      fill_in("Step 4: #{section["parts"].last["prompt"]}", with: synthesis)

      expected = StructuredAnswer.encode({ "part_1" => best, "synthesis" => synthesis }, section)
      expect(hidden_answer.value).to eq(expected)
      wait_for { user.daily_responses.reload.first&.answers&.dig("system_design") == expected }
      expect(user.daily_responses.sole.answered?("system_design")).to be(true)

      visit root_path
      wait_for_js
      expect(find_field(best_text)).to be_checked
      expect(find_field("Step 4: #{section["parts"].last["prompt"]}").value).to eq(synthesis)
    end
  end

  it "composes the same stored answer the server encodes, whatever characters the learner types" do
    travel_to(a_weekday) do
      user = create_fake_provider_user
      section = create_guided_set(user).problem_set.fetch("system_design")
      visit_as(user)
      wait_for_js
      written = find_field("Step 4: #{section["parts"].last["prompt"]}")

      aggregate_failures do
        [ 'a "quoted" word', 'a \\ backslash', "two\nlines", "a\ttab", "café naïve", "an emoji 🚀", "line separator",
          "</script><b>x</b>", "a \u0001 control" ].each do |typed|
          page.execute_script("arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', { bubbles: true }))",
            written, typed)

          expect(hidden_answer.value).to eq(StructuredAnswer.encode({ "synthesis" => typed }, section)), "for #{typed.inspect}"
        end
      end
    end
  end
end
